import '../../data/api/relay_api.dart';
import '../../data/models/campaign.dart';
import '../../data/models/catalog.dart';
import '../../data/models/offer.dart';
import '../../data/models/order.dart';
import '../../data/models/temp_mail.dart';
import '../money.dart';
import 'analytics.dart';

/// Every event the app sends, in one place: the names PostHog's funnels and
/// dashboards are built on, so renaming one here breaks them there.
///
/// Properties are plain facts about the catalog and the order: brand and
/// item keys, amounts in dinars, the payment method. Never a code, a phone
/// number or what was typed into a payment form. A search's text is sent,
/// so the shelf can learn what people look for and do not find.
extension CardsEvents on Analytics {
  // The shelf.

  void brandViewed(CardBrand brand) =>
      capture('brand_viewed', {'brand': brand.key, 'category': brand.category});

  void brandShared(CardBrand brand) =>
      capture('brand_shared', {'brand': brand.key});

  void categorySelected(String category) =>
      capture('category_selected', {'category': category});

  void searched(String query, int results) =>
      capture('search_performed', {'query': query, 'results': results});

  // Buying.

  void checkoutStarted(CardBrand brand, CardItem item, int quantity) =>
      capture('checkout_started', {
        'brand': brand.key,
        'item': item.key,
        'quantity': quantity,
        'price': dinars(item.price),
      });

  void paymentMethodSelected(String method) =>
      capture('payment_method_selected', {'method': method});

  /// A bank-card order's payment opened: `native` (the app's card form) or
  /// `hosted` (Dafa's page). The payment-form experiment's funnel starts here.
  void paymentFormShown(String form) =>
      capture('payment_form_shown', {'form': form});

  void orderPlaced(CardOrder order) => capture('order_placed', _order(order));

  // Offers (features/offers). Each is told with its id and kind, so a funnel
  // runs from a badge seen to the order that took the offer.

  /// An offer's badge or banner came on screen ([surface]: home, brand,
  /// esim, checkout), once per offer and surface in a session.
  void offerSeen(CardOffer offer, String surface) =>
      capture('offer_seen', _offer(offer, {'surface': surface}));

  /// The customer turned the offer on or off at checkout.
  void offerToggled(CardOffer offer, {required bool on}) =>
      capture('offer_toggled', _offer(offer, {'on': on}));

  /// A nudge to a better deal (one more card, a higher tier) was shown.
  void offerNudgeShown(CardOffer offer, String nudge) =>
      capture('offer_nudge_shown', _offer(offer, {'nudge': nudge}));

  static Map<String, Object> _offer(
    CardOffer offer,
    Map<String, Object> more,
  ) => {
    'offer_id': offer.id,
    'offer_kind': offer.kind.name,
    'for_everyone': offer.forEveryone,
    ...more,
  };

  /// The relay refused the order, or Dafa would not start its payment. Dafa's
  /// own code and the relay's `detail` (written for the operator) say which
  /// step refused. The detail quotes Dafa's own sentences, so any long run of
  /// digits in it is masked here: a payer's number never leaves the phone.
  void orderPlaceFailed(Object error, {required String method}) {
    final body = error is RelayApiException ? error.body : const {};
    final gatewayCode = body['gateway_code'];
    final detail = body['detail'];
    capture('order_place_failed', {
      'error_code': errorCodeOf(error),
      'method': method,
      if (gatewayCode is String && gatewayCode.isNotEmpty)
        'gateway_code': gatewayCode,
      if (detail is String && detail.isNotEmpty) 'detail': _masked(detail),
    });
  }

  /// [text] cut short, with every run of six digits or more (a phone or a
  /// card number) replaced.
  static String _masked(String text) {
    final masked = text.replaceAll(_longNumber, '•••');
    return masked.length <= 200 ? masked : masked.substring(0, 200);
  }

  static final _longNumber = RegExp(
    r'[0-9\u0660-\u0669](?:[ -]?[0-9\u0660-\u0669]){5,}',
  );

  /// Dafa's card page did not load in the app's web view.
  void paymentPageLoadFailed(CardOrder order, String reason) => capture(
    'payment_page_load_failed',
    {'order_id': order.id, 'reason': reason},
  );

  /// What Dafa's card page showed or did ([DafaPageNote.kind]): the app
  /// opening Moamalat's form for the payer, the page's status line, an error
  /// Moamalat gave it, or an alert. The page is masked in session replays,
  /// so this is how a payment that stops there can be told apart.
  void paymentPageNote(CardOrder order, String kind, String text) =>
      capture('payment_page_note', {
        'order_id': order.id,
        'kind': kind,
        if (text.isNotEmpty) 'text': _masked(text),
      });

  /// Moamalat refused the app's own card form at [step] (`open` the
  /// checkout, `charge` the card, `verify` after the bank's page), with its
  /// `message` code and the bank's text. Never the card itself.
  void cardChargeRefused(
    CardOrder order, {
    required String step,
    required int code,
    required String detail,
  }) => capture('card_charge_refused', {
    'order_id': order.id,
    'step': step,
    'code': code,
    if (detail.isNotEmpty) 'detail': _masked(detail),
  });

  /// Dafa's card page closed: `returned` (its «المتابعة»), `settled` (the
  /// relay heard first) or `closed` (the payer closed it). `status` is the
  /// order as the app knew it then: a `settled` page may have ended unpaid.
  void paymentPageClosed(
    CardOrder order, {
    required String result,
    required Duration open,
  }) => capture('payment_page_closed', {
    'order_id': order.id,
    'result': result,
    'status': order.status.name,
    'seconds': open.inSeconds,
  });

  /// Paid, whatever happens next: the money event. `revenue` (in dinars) is
  /// what revenue analytics reads.
  void orderPaid(CardOrder order) => capture('order_paid', {
    ..._order(order),
    'revenue': dinars(order.total),
    'currency': 'LYD',
  });

  void orderDelivered(CardOrder order) =>
      capture('order_delivered', _order(order));

  /// Refunded, failed, expired or called off.
  void orderEnded(CardOrder order) => capture('order_ended', {
    ..._order(order),
    'status': order.status.name,
    'error_code': order.errorCode,
  });

  // The waiting game, offered while a late order is on its way: whether it
  // keeps people company is the question these answer.

  void runnerShown(CardOrder order) =>
      capture('runner_shown', {'order_id': order.id, 'brand': order.brandKey});

  void runnerPlayed({
    required int score,
    required int coins,
    required bool best,
    required Duration took,
  }) => capture('runner_played', {
    'score': score,
    'coins': coins,
    'best': best,
    'seconds': took.inSeconds,
  });

  // After buying.

  void codeAction(String action, {required String brand}) =>
      capture('code_action', {'action': action, 'brand': brand});

  // The account.

  void signInStarted() => capture('sign_in_started');

  void signInCodeRequested() => capture('sign_in_code_requested');

  void signedIn() => capture('signed_in');

  void signInFailed(String step, String errorCode) =>
      capture('sign_in_failed', {'step': step, 'error_code': errorCode});

  void signedOut() => capture('signed_out');

  void accountDeleted() => capture('account_deleted');

  // «بريد مؤقت» (features/temp_mail). Never the address, a mail's words or a
  // code: only that something happened, and the sender's site
  // (`instagram.com`), which is what tells which sign-ups it serves.

  /// The box's page opened, from [source]: home, link, notice.
  void tempMailOpened(String source) =>
      capture('temp_mail_opened', {'source': source});

  void tempMailCreated({required Duration took}) =>
      capture('temp_mail_created', {'ms': took.inMilliseconds});

  void tempMailCreateFailed(String errorCode) =>
      capture('temp_mail_create_failed', {'error_code': errorCode});

  void tempMailAddressCopied() => capture('temp_mail_address_copied');

  /// A mail arrived while the app was open, [after] the box was made.
  void tempMailReceived(MailSummary mail, {required Duration after}) =>
      capture('temp_mail_received', {
        'site': mail.from.site,
        'has_code': mail.code != null,
        'seconds': after.inSeconds,
      });

  void tempMailMessageOpened(MailSummary mail) => capture(
    'temp_mail_message_opened',
    {'site': mail.from.site, 'has_code': mail.code != null},
  );

  /// A code copied, from [from]: row, message, notice.
  void tempMailCodeCopied(String from) =>
      capture('temp_mail_code_copied', {'from': from});

  void tempMailLinkOpened({required bool action}) =>
      capture('temp_mail_link_opened', {'action': action});

  /// The box ended: deleted, expired, replaced, gone (at mail.tm).
  void tempMailEnded(String reason) =>
      capture('temp_mail_ended', {'reason': reason});

  // Language.

  /// The customer switched the app's language from [from] to [to]. Every
  /// event carries the language itself (`lang`, see followLanguage).
  void languageChanged({required String from, required String to}) =>
      capture('language_changed', {'from': from, 'to': to});

  // Notifications.

  void pushPermission({required bool granted}) =>
      capture('push_permission', {'granted': granted});

  void pushOpened({required String link, required String campaign}) =>
      capture('push_opened', {'link': link, 'campaign': campaign});

  void onboardingFinished({required bool skipped, required int step}) =>
      capture('onboarding_finished', {'skipped': skipped, 'step': step});

  // Where customers come from. A campaign code is the operator's, printed on
  // posters: not the customer's secret.

  void attributionAnswered({
    required String heardFrom,
    required bool hasCode,
  }) => capture('attribution_answered', {
    'heard_from': heardFrom.isEmpty ? 'skipped' : heardFrom,
    'has_code': hasCode,
  });

  /// «من أين سمعت عنا؟» as a fact about the customer, not only an event.
  void heardFrom(String answer) => setPersonOnce({'heard_from': answer});

  void campaignCodeChecked({required bool valid}) =>
      capture('campaign_code_checked', {'valid': valid});

  void campaignRewardShown(CampaignReward reward) =>
      capture('campaign_reward_shown', {
        'campaign': reward.code,
        'kind': reward.kind,
        'via': reward.via,
        'amount': dinars(reward.amount),
      });

  static Map<String, Object> _order(CardOrder order) => {
    'order_id': order.id,
    'brand': order.brandKey,
    'item': order.itemKey,
    'quantity': order.quantity,
    'total': dinars(order.total),
    'discount': dinars(order.discount),
    if (order.offerId.isNotEmpty) 'offer_id': order.offerId,
    'fee': dinars(order.fee),
    'credit_used': dinars(order.creditUsed),
    'method': order.method.isEmpty ? 'credit' : order.method,
  };
}

/// An amount in dinars, as PostHog sums it.
double dinars(Money money) => money.dirhams / 1000;

/// The relay's reason for a refusal, or what kind of failure it was: what an
/// event says went wrong, never the message itself.
String errorCodeOf(Object error) => switch (error) {
  RelayApiException(:final code) when code.isNotEmpty => code,
  RelayApiException(:final status) => 'http_$status',
  _ => error.runtimeType.toString(),
};
