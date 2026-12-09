import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'core/analytics/analytics.dart';
import 'core/analytics/frame_watch.dart';
import 'core/esim/esim_device.dart';
import 'core/push/push.dart';
import 'data/accounts/saved_accounts.dart';
import 'data/api/relay_api.dart';
import 'data/repositories/attribution_repository.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/catalog_repository.dart';
import 'data/repositories/esim_repository.dart';
import 'data/repositories/orders_repository.dart';
import 'features/offers/offers_model.dart';
import 'data/session/session_store.dart';
import 'data/settings/app_settings.dart';
import 'data/settings/recent_countries.dart';
import 'data/vault/card_vault.dart';
import 'data/vault/code_vault.dart';
import 'data/vault/esim_vault.dart';
import 'data/vault/orders_vault.dart';
import 'data/vault/payer_vault.dart';
import 'features/checkout/payment_memory.dart';
import 'features/card_payment/moamalat_client.dart';
import 'features/links/link_inbox.dart';
import 'features/my_cards/my_cards_memory.dart';
import 'features/runner/runner_audio.dart';
import 'features/runner/runner_board.dart';
import 'features/runner/runner_records.dart';
import 'features/temp_mail/temp_mail_model.dart';
import 'data/api/mail_tm_api.dart';
import 'data/vault/temp_mail_vault.dart';
import 'shared/art_preloader.dart';

/// Everything the screens use, built once at launch. Screens get it from
/// [CardsScope]; tests and the preview harness build it with fakes.
class CardsDependencies {
  CardsDependencies({
    required this.config,
    required this.auth,
    required this.catalog,
    required this.orders,
    required this.vault,
    required this.lock,
    AppSettings? settings,
    MoamalatClient? moamalat,
    CardVault? cards,
    PayerVault? payers,
    LinkInbox? links,
    AttributionRepository? attribution,
    Analytics? analytics,
    Push? push,
    SavedAccounts? accounts,
    EsimRepository? esim,
    EsimVault? esimVault,
    EsimCompatibility? esimCompatibility,
    RunnerAudio? runnerAudio,
    TempMail? tempMail,
    this.preferences,
    this.art,
  }) : settings = settings ?? AppSettings(),
       tempMail =
           tempMail ??
           TempMail(
             api: MailTmApi(),
             vault: MemoryTempMailVault(),
             available: false,
             followLifecycle: false,
           ),
       runnerAudio = runnerAudio ?? NoRunnerAudio(),
       accounts = accounts ?? SavedAccounts(preferences: preferences),
       esim =
           esim ??
           EsimRepository(
             api: auth.api,
             preferences: preferences,
             vault: esimVault,
             owner: () => auth.session.value?.customerId ?? '',
           ),
       analytics = analytics ?? NoAnalytics(),
       push = push ?? NoPush(),
       moamalat = moamalat ?? MoamalatClient(),
       cards = cards ?? MemoryCardVault(),
       payerVault = payers ?? MemoryPayerVault(),
       links = links ?? LinkInbox(),
       attribution =
           attribution ??
           AttributionRepository(
             api: auth.api,
             isSignedIn: () => auth.isSignedIn,
           ) {
    _esimCompatibility = esimCompatibility;
    // What was read for one customer is never shown to the next.
    auth.session.addListener(() {
      orders.forget();
      this.esim.forget();
      myCards.forget();
      offers
        ..forget()
        ..refresh();
    });
    // An order may have used an offer up.
    orders.changes.addListener(offers.refresh);
    // A payment that went through is how the next checkout knows how this
    // customer pays.
    orders.onPaid = (order) => payments.paid(order);
    // Signed out from elsewhere: nothing of the customer's stays here.
    auth.onEnded = () => unawaited(forgetCustomer());
    // A link's campaign code is taken as the link arrives; a followed
    // campaign's own page opens after it.
    this.links.onOpen ??= this.attribution.openedLink;
    this.attribution.onLanding ??= (landing) =>
        this.links.open(Uri.parse(landing));
  }

  final EsimRepository esim;
  EsimCompatibility? _esimCompatibility;

  /// Clears what this phone holds of the customer who just left: their
  /// cards' codes, saved bank cards and wallets, top-up accounts, eSIMs and
  /// orders. Each on its own: one store that fails must not keep the others
  /// (it is cleared at the next sign-out).
  Future<void> forgetCustomer() async {
    for (final clear in [
      vault.clear,
      cards.clear,
      payments.clear,
      accounts.clear,
      recentCountries.clear,
      esim.clearKept,
      orders.clearKept,
    ]) {
      try {
        await clear();
      } on Object {
        // Left for the next sign-out.
      }
    }
  }

  /// How the customer last paid, and the wallets' numbers they paid from.
  late final PaymentMemory payments = PaymentMemory(
    payers: payerVault,
    preferences: preferences,
  );

  /// The offers the shelf, the brand pages and the checkout show.
  late final OffersModel offers = OffersModel(
    api: auth.api,
    isSignedIn: () => auth.isSignedIn,
    analytics: analytics,
  );

  /// «كروتي» as it last stood, shown at once on the next visit.
  final MyCardsMemory myCards = MyCardsMemory();

  /// A phone other than this one: tests and the preview harness.
  void overrideEsimCompatibility(EsimCompatibility compatibility) =>
      _esimCompatibility = compatibility;

  /// What this phone says about eSIMs, read once.
  EsimCompatibility get esimCompatibility =>
      _esimCompatibility ??= EsimCompatibility(repository: esim);

  /// The real thing: the relay over HTTPS, the session in the keychain.
  factory CardsDependencies.live(CardsConfig config) {
    final preferences = SharedPreferencesAsync();
    final sessions = SecureSessionStore();
    final api = RelayApi(baseUrl: config.relayBaseUrl, sessions: sessions);
    final settings = AppSettings(preferences: preferences);
    api.language = () => settings.locale.languageCode;
    final analytics = PostHogAnalytics.forConfig(config);
    late final AuthRepository auth;
    final attribution = AttributionRepository(
      api: api,
      isSignedIn: () => auth.isSignedIn,
      preferences: preferences,
      analytics: analytics,
    );
    auth = AuthRepository(
      api: api,
      sessions: sessions,
      preferences: preferences,
      attribution: attribution,
      analytics: analytics,
    );
    final catalog = CatalogRepository(
      api: api,
      channel: config.channel,
      preferences: preferences,
    );
    final codeVault = SecureCodeVault();
    return CardsDependencies(
      config: config,
      auth: auth,
      attribution: attribution,
      catalog: catalog,
      // A browser keeps art in its own store, out of the app's reach.
      art: kIsWeb ? null : ArtPreloader(catalog: catalog),
      orders: OrdersRepository(
        api: api,
        channel: config.channel,
        analytics: analytics,
        preferences: preferences,
        kept: SecureOrdersVault(),
        codes: codeVault,
        owner: () => auth.session.value?.customerId ?? '',
      ),
      vault: codeVault,
      cards: SecureCardVault(),
      payers: SecurePayerVault(),
      esimVault: SecureEsimVault(),
      lock: CodeLock(settings: settings),
      settings: settings,
      analytics: analytics,
      push: FirebasePush.forPlatform(
        channel: config.channel,
        analytics: analytics,
        preferences: preferences,
      ),
      runnerAudio: MixedRunnerAudio(),
      // mail.tm answers browsers from its own site only, and its terms
      // forbid a proxy: the box is the phone apps'.
      tempMail: TempMail(
        api: MailTmApi(),
        vault: SecureTempMailVault(),
        available: !kIsWeb,
        analytics: analytics,
      ),
      preferences: preferences,
    );
  }

  final CardsConfig config;
  final AuthRepository auth;
  final CatalogRepository catalog;

  /// Readies stored art ahead of the shelf; none in tests.
  final ArtPreloader? art;
  final OrdersRepository orders;

  /// Delivered codes on the device, and the biometric lock in front of them.
  final CodeVault vault;
  final CodeLock lock;

  /// Language, light or dark, and the code lock: the customer's choices.
  final AppSettings settings;

  /// Bank cards: the phone pays Moamalat itself, in the app's own form.
  final MoamalatClient moamalat;

  /// Bank cards the customer chose to keep on this phone.
  final CardVault cards;

  /// The wallets' numbers payments went through from ([payments] reads it).
  final PayerVault payerVault;

  /// Links to places in the app (`https://cards.dftr.ly/…`) waiting to open.
  final LinkInbox links;

  /// Where the customer came from: a campaign's code and their answer to
  /// «من أين سمعت عنا؟», held until the relay has them.
  final AttributionRepository attribution;

  /// Product analytics and feature flags (PostHog), or nothing.
  final Analytics analytics;

  /// Where frames drop on this phone, sent with [analytics].
  late final FrameWatch frames = FrameWatch(analytics);

  /// Notifications (Firebase Cloud Messaging), or nothing.
  final Push push;

  /// The accounts top-ups went to from this phone, offered again.
  final SavedAccounts accounts;

  /// The countries cards were last chosen for, offered first again.
  late final RecentCountries recentCountries = RecentCountries(
    preferences: preferences,
  );

  /// Small per-device choices (the last payment method). Null in tests.
  final SharedPreferencesAsync? preferences;

  /// «بريد مؤقت»: a throwaway mailbox at mail.tm, one at a time.
  final TempMail tempMail;

  /// The waiting game's sounds: silent unless the app is the real one.
  final RunnerAudio runnerAudio;

  /// The waiting game's best runs on this phone.
  late final RunnerRecords runnerRecords = RunnerRecords(
    preferences: preferences,
  );

  /// The waiting game's leaderboard, shared by every customer.
  late final RunnerBoardRepository runnerBoard = RunnerBoardRepository(
    api: auth.api,
    isSignedIn: () => auth.isSignedIn,
  );
}
