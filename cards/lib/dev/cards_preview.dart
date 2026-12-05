// Dev-only preview harness for «دفتر كروت» (safe to delete): a separate web
// entrypoint, never imported by lib/main.dart, so it does not ship.
//
//   make cards-preview, then ?screen=board | home | brand | brand-itunes |
//   brand-countries | brand-countries-few | brand-countries-mid | country-sheet |
//   sign-in | sign-in-code | checkout | wallet-code | preparing |
//   preparing-play | preparing-slow | refunded | reveal | my-cards | account | signed-out |
//   notice | splash | payment-page (&url=) ; top-ups by ID: topup (a game the relay looks up) |
//   topup-saved | topup-zone | topup-server | topup-telegram | topup-steam |
//   topup-gift | topup-checkout | topup-preparing | topup-done |
//   topup-receipt | topup-refunded | topup-board ;
//   add &theme=dark for dark, &channel=ios|play for a store
//   build's shelf
//   and &lang=en or &lang=fr for English or French (only while
//   AppSettings.languageChoice is on).
//
//   ?screen=home plays scripted purchases: a chip on top says how the next
//   one ends (card, refund, review, unpaid, wrong code, declined, offline)
//   and each purchase moves it on.
//
//   make cards-preview-live: the same, signed in, on the real shelf of a local
//   relay (make relay-run, catalog pushed) - `?screen=home` is the whole app
//   with nothing to sign in to and nothing really paid.
//
// Every screen runs its real code against the fixture relay
// (cards_fixtures.dart). The board lays the main ones out in phone frames.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:http/http.dart' as http;

import '../src/features/runner/runner_audio.dart';
import 'runner_lab.dart';

import '../src/app.dart';
import '../src/core/push/push.dart';
import '../src/data/models/catalog.dart';
import '../src/data/models/customer.dart';
import '../src/data/models/order.dart';
import '../src/design/cards_theme.dart';
import '../src/design/cards_tokens.dart';
import '../src/features/card_payment/payment_page_view.dart';
import '../src/features/brand/brand_page.dart';
import '../src/features/brand/country_choice.dart';
import '../src/features/brand/country_sheet.dart';
import '../src/features/esim/esim_banner_art.dart';
import '../src/shared/card_art.dart';
import '../src/shared/esim_card_art.dart';
import '../src/shared/tilt_card.dart';
import '../src/features/home/brand_tile.dart';
import 'bundle_concept.dart';
import '../src/features/links/cards_link.dart';
import '../src/features/card_payment/card_payment_page.dart';
import '../src/features/checkout/checkout_model.dart';
import '../src/data/vault/payer_vault.dart';
import '../src/features/checkout/payment_memory.dart';
import '../src/features/checkout/payer_dialog.dart';
import '../src/features/card_payment/saved_payments_page.dart';
import '../src/features/checkout/checkout_sheet.dart';
import '../src/features/legal/about_page.dart';
import '../src/features/legal/legal_document.dart';
import '../src/features/legal/legal_page.dart';
import '../src/features/onboarding/onboarding_page.dart';
import '../src/features/orders/order_progress_page.dart';
import '../src/features/orders/order_watcher.dart';
import '../src/features/reveal/reveal_page.dart';
import '../src/data/models/campaign.dart';
import '../src/features/attribution/reward_sheet.dart';
import '../src/features/shell/cards_shell.dart';
import '../src/features/sign_in/sign_in_sheet.dart';
import '../src/features/topup/account_form_model.dart';
import '../src/features/topup/topup_done_page.dart';
import '../src/features/topup/topup_order_page.dart';
import '../src/dependencies.dart';
import '../src/shared/cards_scope.dart';
import 'cards_fixtures.dart';
import '../src/core/esim/esim_device.dart';
import '../src/core/money.dart';
import '../src/data/models/esim.dart';
import '../src/features/esim/esim_checkout.dart';
import '../src/features/esim/esim_destination_page.dart';
import '../src/features/esim/esim_page.dart';
import '../src/features/esim/esim_plan_sheet.dart';
import '../src/features/esim/esim_store_page.dart';
import 'perf_binding.dart';
import 'preview_scenarios.dart';
import 'raster_lab.dart';
import 'scenario_chip.dart';
import 'splash_lab.dart';

/// Where `&perf` lines go, once it is on.
void Function(String line)? _perfEmit;

/// With `&perf`, the shelf's scroll position (`S pixels vsync`) at each
/// frame it moves, to tell what came into view at a slow frame.
class _ScrollLog extends StatelessWidget {
  const _ScrollLog({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final emit = _perfEmit;
    if (emit == null) {
      return child;
    }
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical) {
          emit(
            'S ${n.metrics.pixels.round()} '
            '${SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds}',
          );
        }
        return false;
      },
      child: child,
    );
  }
}

Future<void> main() async {
  // Plain addresses like the real web build. The path opens like a tapped
  // cards.dftr.ly link: /category/gaming?screen=home, /brand/pubg?screen=home.
  usePathUrlStrategy();
  final query = Uri.base.queryParameters;
  // A phone has no address to carry them: there the build says which screen
  // (--dart-define=CARDS_PREVIEW_SCREEN=home, CARDS_PREVIEW_THEME=dark).
  final screen =
      query['screen'] ??
      const String.fromEnvironment(
        'CARDS_PREVIEW_SCREEN',
        defaultValue: 'board',
      );
  // `&slow=8`: every animation eight times slower, to look at a transition.
  timeDilation = double.tryParse(query['slow'] ?? '') ?? 1;
  // `&perf=1`: each frame's build and raster time on the console, for the
  // web performance runs (one line a frame, `FT build raster span` in µs).
  if (query['perf'] != null) {
    // `&perf=post`: the lines go to the serving origin's `/perf` instead, a
    // second's worth at a time, for a phone's Safari whose console nobody
    // can read: with each frame's vsync time, its phases (`PH`, see
    // [PerfBinding]) and every touch going down or up (`P`), on one clock.
    final post = query['perf'] == 'post';
    final pending = <String>[];
    // ignore: avoid_print
    void emit(String line) => post ? pending.add(line) : print(line);
    _perfEmit = emit;
    if (post) {
      PerfBinding.ensureInitialized(emit);
      Timer.periodic(const Duration(seconds: 1), (_) {
        if (pending.isEmpty) return;
        http.post(Uri.base.resolve('/perf'), body: pending.join('\n')).ignore();
        pending.clear();
      });
      GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
        if (event is! PointerDownEvent && event is! PointerUpEvent) return;
        final kind = event is PointerDownEvent ? 'down' : 'up';
        emit('P $kind ${event.timeStamp.inMicroseconds}');
      });
    } else {
      WidgetsFlutterBinding.ensureInitialized();
    }
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final t in timings) {
        emit(
          'FT ${t.buildDuration.inMicroseconds} '
          '${t.rasterDuration.inMicroseconds} ${t.totalSpan.inMicroseconds}'
          '${post ? ' ${t.timestampInMicroseconds(FramePhase.vsyncStart)}' : ''}',
        );
      }
    });
  }
  final dark =
      (query['theme'] ?? const String.fromEnvironment('CARDS_PREVIEW_THEME')) ==
      'dark';
  // `&platform=ios` or `android`: the page as that phone's browser has it
  // (the web «get the app» bar). A desktop browser's phone emulation still
  // reports a Mac, so it has to be said.
  // Only a debug build may set it: a release build of the harness (fast to
  // load on a phone's Safari) leaves the platform alone.
  if (kDebugMode) {
    debugDefaultTargetPlatformOverride = switch (query['platform']) {
      'ios' => TargetPlatform.iOS,
      'android' => TargetPlatform.android,
      _ => null,
    };
  }
  const shelfRelay = String.fromEnvironment('CARDS_PREVIEW_RELAY');
  // The whole app plays scripted purchases: each one ends the next way.
  final scenarios = screen == 'home' ? PreviewScenarios() : null;
  final dependencies = fixtureDependencies(
    esim: true,
    // The waiting game plays its real sounds, to try them by ear.
    runnerAudio: MixedRunnerAudio(),
    signedIn:
        screen != 'signed-out' &&
        screen != 'offers-signed-out' &&
        !screen.startsWith('sign-in') &&
        !screen.startsWith('heard-from'),
    shelfRelay: shelfRelay.isEmpty ? null : Uri.parse(shelfRelay),
    // The customer holds a segment offer: checkout shows it taken off.
    offers: fixtureOffers,
    // A late card stays late however often the page asks.
    client: switch (screen) {
      'preparing-slow' ||
      'preparing-play' => fixtureRelay(orderStatus: 'fulfilling'),
      'topup-preparing' => fixtureRelay(
        orderStatus: 'fulfilling',
        topUps: true,
      ),
      _ => null,
    },
    // The shelf has the cards sent to an account too, and their look-ups
    // take as long as a game's do.
    topUps: true,
    lookUpTakes: const Duration(milliseconds: 900),
    scenarios: scenarios,
    // The card form's Moamalat: `&card=verify` has the bank ask for its
    // code, `&card=decline` refuses the card.
    moamalat: FakeMoamalatClient(
      verify: query['card'] == 'verify',
      decline: query['card'] == 'decline',
    ),
    // `&channel=ios` or `play`: the shelf as a store build has it (games and
    // gift cards «على الموقع» while the console says so).
    channel: query['channel'] ?? 'apk',
    // Saved payments: a card, three wallets, Sadad the preferred way.
    payers: _savedPayments.contains(screen) ? _previewPayers() : null,
  );
  if (_savedPayments.contains(screen)) {
    await dependencies.cards.keep(
      number: '5078031234564821',
      name: 'NOOR ALI',
      expiryMonth: 8,
      expiryYear: 28,
    );
    await dependencies.payments.paid(
      CardOrder.fromJson(fixtureOrder(id: 'seed', method: 'dafa_sadad')),
    );
  }
  dependencies.settings.setLanguage(query['lang'] ?? 'ar');
  // `&phone=none`: a phone with no eSIM. `&phone=old`: one too old to install
  // from a link. Otherwise a current iPhone.
  dependencies.overrideEsimCompatibility(
    EsimCompatibility(
      repository: dependencies.esim,
      device: _PreviewPhone(query['phone'] ?? ''),
    ),
  );
  if (screen != 'topup') {
    // Two Free Fire players this phone topped up before.
    await dependencies.accounts.remember('tu-free-fire', {
      'player_id': '7788990011',
    }, name: 'Noor.FF');
    await dependencies.accounts.remember('tu-free-fire', {
      'player_id': '5123456789',
    }, name: 'ShadowFox_LY');
  }
  if (screen == 'offers' || screen == 'offers-signed-out') {
    // As an offer's notification opens it: over the shelf.
    Future.delayed(
      const Duration(seconds: 2),
      () => dependencies.links.open(const OffersLink().uri),
    );
  }
  if (screen == 'heard-from-link') {
    // As if the app had opened cards.dftr.ly/go/UNI1.
    dependencies.attribution
      ..openedLink(Uri.parse('https://cards.dftr.ly/go/UNI1'))
      ..offer = CampaignOffer.fromJson(fixtureCampaign);
  }
  if (screen == 'notice') {
    Future.delayed(const Duration(seconds: 2), () {
      dependencies.push.arrived(
        PushNotice(
          title: 'رمز بطاقتك جاهز',
          body: 'ليبيانا · 10 دينار: اضغط لعرض الرمز.',
          order: 'order-1',
          onOpen: () => dependencies.links.open(
            Uri.parse('https://cards.dftr.ly/my-cards/order-1'),
          ),
        ),
      );
    });
  }
  runApp(
    _DuoColumn(
      on: query['duo'] != null,
      child: CardsApp(
        dependencies: dependencies,
        overlay: scenarios == null
            ? null
            : (context, child) => Stack(
                children: [
                  _ScrollLog(child: child!),
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 6,
                    left: 12,
                    right: 12,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ScenarioChip(scenarios: scenarios),
                    ),
                  ),
                ],
              ),
        home: Theme(
          data: dark ? CardsTheme.dark() : CardsTheme.light(),
          child: screen == 'board'
              ? const _Board()
              : PreviewSurface(screen: screen),
        ),
      ),
    ),
  );
}

final CardBrand _libyana = CardBrand.fromJson(
  (fixtureCatalog['brands'] as List).first as Map<String, dynamic>,
);
final CardBrand _itunes = CardBrand.fromJson(
  (fixtureCatalog['brands'] as List)[4] as Map<String, dynamic>,
);
CardBrand _topUp(int index) => CardBrand.fromJson(fixtureTopUpBrands[index]);

/// A brand of the fixture shelf by key.
CardBrand _fixtureBrand(String key) => CardBrand.fromJson(
  (fixtureCatalog['brands'] as List).cast<Map<String, dynamic>>().firstWhere(
    (b) => b['key'] == key,
  ),
);

String _param(String name, String fallback) =>
    Uri.base.queryParameters[name] ?? fallback;

/// The Free Fire account typed in, for the checkout to send to.
AccountFormModel _typedAccount(CardsDependencies dependencies) {
  final brand = _topUp(0);
  return AccountFormModel(
      brand: brand,
      orders: dependencies.orders,
      accounts: dependencies.accounts,
      signedIn: () => true,
    )
    ..itemKey = brand.items[2].key
    ..controllerOf('player_id').text = '5123456789';
}

/// The drawings the lab times, each alone and before the one known to be
/// costly, so a slow one is that one's own cost.
List<(String, Widget)> _rasterLabItems() {
  Widget box(Widget child, {double w = 300, double h = 200}) => Center(
    child: SizedBox(width: w, height: h, child: child),
  );
  // Ways to draw the eSIM banner's round-ended strokes, one kind each.
  Widget prim(void Function(Canvas canvas, Size size) paint) =>
      box(CustomPaint(painter: _LabPaint(paint)), w: 200, h: 150);
  final c = const Offset(100, 80);
  final amber = Paint()..color = const Color(0xFFF0A93C);
  Paint stroke(StrokeCap cap, [double w = 1.8]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = cap
    ..color = const Color(0xFFF0A93C);
  // A dash's own shape: what a round-capped stroke covers, filled.
  Path capsule(Offset a, Offset b, double w) {
    final d = b - a;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: d.distance + w, height: w),
      Radius.circular(w / 2),
    );
    final m = Matrix4.identity()
      ..translateByDouble((a.dx + b.dx) / 2, (a.dy + b.dy) / 2, 0, 1)
      ..rotateZ(d.direction);
    return (Path()..addRRect(rrect)).transform(m.storage);
  }

  // An arc's own band with its round ends, filled.
  Path band(Rect oval, double start, double sweep, double w) {
    final outer = oval.inflate(w / 2), inner = oval.deflate(w / 2);
    Offset on(Rect r, double t) => Offset(
      r.center.dx + r.width / 2 * math.cos(t),
      r.center.dy + r.height / 2 * math.sin(t),
    );
    return Path()
      ..arcTo(outer, start, sweep, true)
      ..arcToPoint(on(inner, start + sweep), radius: Radius.circular(w / 2))
      ..arcTo(inner, start + sweep, -sweep, false)
      ..arcToPoint(on(outer, start), radius: Radius.circular(w / 2))
      ..close();
  }

  final arcBox = Rect.fromCircle(center: c, radius: 30);
  return [
    ('q-ground', prim((canvas, _) {})),
    (
      'q-capsule-fill',
      prim(
        (canvas, _) =>
            canvas.drawPath(capsule(c, c + const Offset(30, -20), 1.8), amber),
      ),
    ),
    (
      'q-band-fill',
      prim((canvas, _) => canvas.drawPath(band(arcBox, -2.4, 1.7, 6), amber)),
    ),
    (
      'q-butt-line',
      prim(
        (canvas, _) => canvas.drawLine(
          c,
          c + const Offset(30, -20),
          stroke(StrokeCap.butt),
        ),
      ),
    ),
    (
      'q-square-line',
      prim(
        (canvas, _) => canvas.drawLine(
          c,
          c + const Offset(-30, 20),
          stroke(StrokeCap.square),
        ),
      ),
    ),
    (
      'q-butt-arc',
      prim(
        (canvas, _) =>
            canvas.drawArc(arcBox, -2.4, 1.7, false, stroke(StrokeCap.butt, 6)),
      ),
    ),
    (
      'q-round-arc',
      prim(
        (canvas, _) =>
            canvas.drawArc(arcBox, 0.6, 1.7, false, stroke(StrokeCap.round, 6)),
      ),
    ),
    (
      'q-round-dash-path',
      prim((canvas, _) {
        final seam = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: c, width: 120, height: 80),
              const Radius.circular(12),
            ),
          );
        for (final metric in seam.computeMetrics()) {
          for (var d = 0.0; d < metric.length; d += 46) {
            canvas.drawPath(
              metric.extractPath(d, d + 22),
              stroke(StrokeCap.round, 9),
            );
          }
        }
      }),
    ),
    (
      'q-round-line',
      prim(
        (canvas, _) => canvas.drawLine(
          c,
          c + const Offset(30, 20),
          stroke(StrokeCap.round),
        ),
      ),
    ),
  ];
}

/// The previous lab's items, kept for a later run.
// ignore: unused_element
List<(String, Widget)> _rasterLabItemsPainter() {
  Widget box(Widget child, {double w = 300, double h = 200}) => Center(
    child: SizedBox(width: w, height: h, child: child),
  );
  const letters =
      'ببب ب تتت ت ججج ج ححح ح سسس س ششش ش صصص ص ععع ع ففف ف ققق ق '
      'ككك ك للل ل ممم م ننن ن ههه ه ييي ي با ا بد د بر ر بو و بة ة لا '
      '0123456789 ٠١٢٣٤٥٦٧٨٩ د.ل';
  Widget text(TextStyle? Function(TextTheme) of) => Builder(
    builder: (context) =>
        Center(child: Text(letters, style: of(Theme.of(context).textTheme))),
  );
  Widget prim(void Function(Canvas canvas, Size size) paint) =>
      box(CustomPaint(painter: _LabPaint(paint)), w: 200, h: 150);
  final c = const Offset(100, 80);
  final thin = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = const Color(0x38FFFFFF);
  return [
    // The green ground alone: what every item below draws first.
    ('p-ground', prim((canvas, _) {})),
    (
      'p-radial',
      prim(
        (canvas, _) => canvas.drawCircle(
          c,
          70,
          Paint()
            ..shader = const RadialGradient(
              colors: [Color(0x29F0A93C), Color(0x00F0A93C)],
            ).createShader(Rect.fromCircle(center: c, radius: 70)),
        ),
      ),
    ),
    (
      'p-fill-circle',
      prim(
        (canvas, _) =>
            canvas.drawCircle(c, 48, Paint()..color = const Color(0x12FFFFFF)),
      ),
    ),
    ('p-stroke-circle', prim((canvas, _) => canvas.drawCircle(c, 48, thin))),
    (
      'p-stroke-oval',
      prim(
        (canvas, _) => canvas.drawOval(
          Rect.fromCenter(center: c, width: 33, height: 96),
          thin,
        ),
      ),
    ),
    (
      'p-clip-oval',
      prim((canvas, _) {
        canvas.save();
        canvas.clipPath(
          Path()..addOval(Rect.fromCircle(center: c, radius: 48)),
        );
        canvas.drawLine(c - const Offset(48, 0), c + const Offset(48, 0), thin);
        canvas.restore();
      }),
    ),
    (
      'p-round-line',
      prim(
        (canvas, _) => canvas.drawLine(
          c,
          c + const Offset(30, -20),
          Paint()
            ..color = const Color(0xFFF0A93C)
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round,
        ),
      ),
    ),
    (
      'p-rotated-glyph',
      prim((canvas, _) {
        final plane = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: String.fromCharCode(Icons.flight_rounded.codePoint),
            style: TextStyle(
              fontFamily: Icons.flight_rounded.fontFamily,
              fontSize: 12,
              color: const Color(0xFFFFFFFF),
            ),
          ),
        )..layout();
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(0.7);
        plane.paint(canvas, Offset.zero);
        canvas.restore();
        plane.dispose();
      }),
    ),
    (
      'p-card-path',
      prim((canvas, _) {
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(-0.16);
        const corner = Radius.circular(4);
        canvas.drawPath(
          Path()
            ..moveTo(-15, -20)
            ..lineTo(8, -20)
            ..lineTo(16, -12)
            ..lineTo(16, 16)
            ..arcToPoint(const Offset(12, 20), radius: corner)
            ..lineTo(-12, 20)
            ..arcToPoint(const Offset(-16, 16), radius: corner)
            ..lineTo(-16, -16)
            ..arcToPoint(const Offset(-12, -20), radius: corner)
            ..close(),
          Paint()..color = const Color(0xFFE6F5F1),
        );
        canvas.restore();
      }),
    ),
    (
      'p-rotated-rrect',
      prim((canvas, _) {
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(-0.16);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-9, -4, 18, 16),
            const Radius.circular(2),
          ),
          Paint()..color = const Color(0xFFF0A93C),
        );
        canvas.restore();
      }),
    ),
    (
      'p-round-arc',
      prim(
        (canvas, _) => canvas.drawArc(
          Rect.fromCircle(center: c, radius: 8),
          -2.45,
          1.76,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFF0F766E),
        ),
      ),
    ),
    ('plane-icon', box(const Icon(Icons.flight_rounded, size: 30))),
    (
      'banner-painter',
      box(
        const CustomPaint(painter: EsimBannerArtPainter(flight: 1, rtl: true)),
        w: 200,
        h: 150,
      ),
    ),
    for (final c in ['TR', 'EG', 'TN', 'MY'])
      ('flag-$c', box(EsimFlag(country: c, width: 44), w: 44, h: 44)),
    (
      'banner-art',
      box(
        const EsimBannerArt(countries: ['TR', 'EG', 'TN', 'MY', 'AE']),
        w: 220,
        h: 150,
      ),
    ),
    (
      'window',
      box(CustomPaint(painter: _LabWindow(), child: const SizedBox.expand())),
    ),
    ('text-headlineMedium', text((t) => t.headlineMedium)),
    ('text-titleLarge', text((t) => t.titleLarge)),
    ('text-labelLarge', text((t) => t.labelLarge)),
    ('text-labelSmall', text((t) => t.labelSmall)),
    ('card-art', box(CardArt(brand: _libyana), w: 340, h: 213)),
    (
      'tilt-card-art',
      box(
        TiltCard(
          radius: CardsRadii.card,
          child: CardArt(brand: _itunes),
        ),
        w: 340,
        h: 213,
      ),
    ),
    ('brand-page', BrandPage(brand: _fixtureBrand('pubg'))),
  ];
}

class _LabPaint extends CustomPainter {
  _LabPaint(this.draw);

  final void Function(Canvas canvas, Size size) draw;

  @override
  void paint(Canvas canvas, Size size) {
    // On the banner's dark green, as on the shelf.
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0B4F49),
    );
    draw(canvas, size);
  }

  @override
  bool shouldRepaint(_LabPaint oldDelegate) => false;
}

class _LabWindow extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => canvas.drawDRRect(
    RRect.fromRectAndRadius(Offset.zero & size, Radius.zero),
    RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(30),
      const Radius.circular(CardsRadii.tile),
    ),
    Paint()..color = const Color(0xFFF7F5F0),
  );

  @override
  bool shouldRepaint(_LabWindow oldDelegate) => false;
}

/// One screen or sheet by name; sheets open over a blank page on load.
class PreviewSurface extends StatelessWidget {
  const PreviewSurface({super.key, required this.screen});

  final String screen;

  @override
  Widget build(BuildContext context) {
    final dependencies = CardsScope.of(context);
    return switch (screen) {
      'home' || 'signed-out' => const CardsShell(),
      // One drawing at a time, first time and again (see [RasterLab]).
      'raster-lab' => RasterLab(emit: _perfEmit, items: _rasterLabItems()),
      'esim' => const EsimStorePage(),
      // Every pairing of badges a shelf tile can wear, at a phone's and a
      // desktop's tile width.
      'badges' => const _BadgeBoard(),
      'bundle' => BundlePageConcept(telecom: _bundleNetworks()),
      'bundle-art' => const BundleArtBoard(),
      'bundle-home' => BundleShelfConcept(telecom: _bundleNetworks()),
      'bundle-logos' => BundlePageConcept(
        telecom: _bundleNetworks(),
        logos: true,
      ),
      'bundle-logos-art' => const BundleArtBoard(logos: true),
      'bundle-logos-home' => BundleShelfConcept(
        telecom: _bundleNetworks(),
        logos: true,
      ),
      'offers' || 'offers-signed-out' => const CardsShell(),
      // An offer's brand page: ?brand=lnet|pubg|apple|almadar|netflix.
      'offer-brand' => BrandPage(brand: _fixtureBrand(_param('brand', 'lnet'))),
      // An offer at checkout: ?brand=…&item=index&qty=n.
      'offer-checkout' => _SheetHost(
        sheet: CheckoutSheet(
          model: CheckoutModel(
            orders: dependencies.orders,
            brand: _fixtureBrand(_param('brand', 'lnet')),
            item: _fixtureBrand(_param('brand', 'lnet'))
                .items[int.parse(_param('item', '0'))],
            quantity: int.parse(_param('qty', '1')),
          )..load(),
        ),
      ),
      // The shelf as a link opens it: a month's trip needing 5 GB, cheapest
      // first; and only what is on offer.
      'esim-filtered' => const EsimStorePage(
        filter: EsimShelfFilter(
          minDays: 30,
          minMb: 5120,
          sort: EsimSort.cheapest,
        ),
      ),
      'esim-offers' => const EsimStorePage(
        filter: EsimShelfFilter(offersOnly: true),
      ),
      'esim-destination' => const EsimDestinationPage(
        destination: 'turkey',
        name: 'تركيا',
      ),
      'esim-plan' => _SheetHost(
        sheet: EsimPlanSheet(
          destination: EsimDestination.fromJson(fixtureEsimDestination),
          plan: EsimDestination.fromJson(fixtureEsimDestination).plans[1],
        ),
      ),
      'esim-checkout' => _SheetHost(
        sheet: CheckoutSheet(
          model: CheckoutModel(
            orders: dependencies.orders,
            brand: esimBrand('تركيا', 'TR'),
            item: CardItem(
              key: 'esim:merhaba-30days-3gb',
              country: '',
              // As the real checkout writes it: the amount isolated.
              label: '\u20663 GB\u2069 · 30 يوماً',
              faceValue: '',
              faceCurrency: '',
              price: Money.parse('82.500'),
              regularPrice: Money.parse('82.500'),
              promoBadge: '',
              available: true,
              rank: 0,
            ),
          )..load(),
        ),
      ),
      'esim-preparing' => OrderProgressPage(
        brand: esimBrand('أوروبا', ''),
        openPaymentPage: false,
        watcher: OrderWatcher(
          orders: dependencies.orders,
          vault: dependencies.vault,
          order: CardOrder.fromJson(
            fixtureOrder(id: 'esim-2', status: 'fulfilling', item: 'esim:x'),
          ),
        ),
      ),
      'esim-install' => const EsimPage(
        iccid: '8900000000000000001',
        justBought: true,
      ),
      'esim-gift' => const EsimPage(iccid: '8900000000000000003'),
      'esim-low' => const EsimPage(iccid: '8900000000000000002'),
      'esim-active' => const EsimPage(iccid: '8900000000000000004'),
      'esim-ended' => const EsimPage(iccid: '8900000000000000005'),
      'my-cards' => const CardsShell(initialTab: 1),
      'account' => const CardsShell(initialTab: 2),
      'brand' => BrandPage(brand: _libyana),
      'brand-itunes' => BrandPage(brand: _itunes),
      // A store sold in many countries: the chosen one, quick picks and
      // «عرض جميع الدول»; -few has three (chips), -mid eight (a sheet with
      // no search); country-sheet opens the searchable sheet over it.
      'brand-countries' => _AfterShelf(
        child: BrandPage(brand: fixtureStoreBrand(soldOut: const {'IT', 'JP'})),
      ),
      'brand-countries-few' => _AfterShelf(
        child: BrandPage(
          brand: fixtureStoreBrand(countries: const ['US', 'SA', 'TR']),
        ),
      ),
      'brand-countries-mid' => _AfterShelf(
        child: _CountrySheetHost(
          brand: fixtureStoreBrand(
            countries: const ['US', 'GB', 'SA', 'AE', 'TR', 'DE', 'FR', 'EG'],
          ),
        ),
      ),
      'country-sheet' => _AfterShelf(
        child: _CountrySheetHost(
          brand: fixtureStoreBrand(soldOut: const {'IT', 'JP'}),
          query: _param('q', ''),
        ),
      ),
      'topup' || 'topup-saved' => BrandPage(brand: _topUp(0)),
      'topup-zone' => BrandPage(brand: _topUp(1)),
      'topup-server' => BrandPage(brand: _topUp(2)),
      'topup-telegram' => BrandPage(brand: _topUp(3)),
      'topup-steam' => BrandPage(brand: _topUp(4)),
      'topup-gift' => BrandPage(brand: _topUp(5)),
      'topup-checkout' => _SheetHost(
        sheet: CheckoutSheet(
          model: CheckoutModel(
            orders: dependencies.orders,
            brand: _topUp(0),
            item: _topUp(0).items[2],
            account: _typedAccount(dependencies),
          )..load(),
        ),
      ),
      'topup-preparing' => OrderProgressPage(
        brand: _topUp(0),
        openPaymentPage: false,
        watcher: OrderWatcher(
          orders: dependencies.orders,
          vault: dependencies.vault,
          order: CardOrder.fromJson(
            fixtureTopUpOrder(id: 'topup-2', status: 'fulfilling'),
          ),
        )..start(),
      ),
      'topup-done' => TopUpDonePage(
        order: CardOrder.fromJson(fixtureTopUpOrder()),
        brand: _topUp(0),
      ),
      // A top-up from «كروتي»: `topup-receipt` arrived; `&order=` any id
      // fixtureTopUpById knows (topup-fulfilling, topup-paid-slow,
      // topup-delivered-reported, topup-delivered-replied, topup-refunded).
      'topup-receipt' => TopUpOrderPage(
        brand: _topUp(0),
        watcher: OrderWatcher(
          orders: dependencies.orders,
          vault: dependencies.vault,
          order: CardOrder.fromJson(
            fixtureTopUpById(
              Uri.base.queryParameters['order'] ?? 'topup-delivered',
            ),
          ),
        ),
      ),
      'topup-refunded' => OrderProgressPage(
        brand: _topUp(0),
        watcher: OrderWatcher(
          orders: dependencies.orders,
          vault: dependencies.vault,
          order: CardOrder.fromJson(fixtureTopUpOrder(status: 'refunded')),
        ),
      ),
      'topup-board' => const _Board(topUps: true),
      'sign-in' => const _SheetHost(sheet: SignInSheet()),
      'sign-in-code' => _SheetHost(
        sheet: SignInSheet(
          initialChallenge: CodeChallenge(
            phone: '218912345678',
            phoneMasked: '091•••678',
            codeLength: 6,
            expiresAt: null,
            resendAt: DateTime.now().add(const Duration(seconds: 27)),
          ),
        ),
      ),
      'saved-payments' || 'saved-payments-empty' => const SavedPaymentsPage(),
      // The checkout of a customer who paid from Sadad before: chosen, and
      // its number shown. `checkout-saved-change` opens the number's dialog.
      'checkout-saved' => _SheetHost(
        sheet: CheckoutSheet(
          model:
              CheckoutModel(
                  orders: dependencies.orders,
                  brand: _libyana,
                  item: _libyana.items[1],
                  payments: dependencies.payments,
                )
                ..setUseCredit(false)
                ..load(),
        ),
      ),
      'payer-change' => _DialogHost(
        open: (context) => showPayerDialog(
          context,
          method: _sadad,
          amount: Money.parse('10.21'),
          initial: const PayerDetails(payer: '0912345678', birthYear: '1990'),
        ),
      ),
      'checkout' => _SheetHost(
        sheet: CheckoutSheet(
          model: CheckoutModel(
            orders: dependencies.orders,
            brand: _libyana,
            item: _libyana.items[1],
            quantity: 2,
          )..load(),
        ),
      ),
      'wallet-code' => _SheetHost(
        sheet: CheckoutSheet(
          model:
              CheckoutModel(
                  orders: dependencies.orders,
                  brand: _libyana,
                  item: _libyana.items[1],
                )
                ..load().then((_) => null)
                ..order = CardOrder.fromJson(
                  fixtureOrder(status: 'awaiting_payment', nextAction: 'otp'),
                ),
        ),
      ),
      'preparing' => OrderProgressPage(
        brand: _libyana,
        openPaymentPage: false,
        watcher: OrderWatcher(
          orders: dependencies.orders,
          vault: dependencies.vault,
          order: CardOrder.fromJson(fixtureOrder(status: 'fulfilling')),
        ),
      ),
      // Paid eight seconds ago: the page opens as an order on its way, and
      // a few seconds later the wait turns long and the game makes its
      // entrance, as it would for a customer.
      'preparing-play' => OrderProgressPage(
        brand: _libyana,
        openPaymentPage: false,
        watcher: OrderWatcher(
          orders: dependencies.orders,
          vault: dependencies.vault,
          order: CardOrder.fromJson(
            fixtureOrder(status: 'fulfilling')
              ..['paid_at'] = DateTime.now()
                  .subtract(const Duration(seconds: 8))
                  .toIso8601String(),
          ),
        ),
      ),
      // Paid four minutes ago and still waiting: the page says to go.
      'preparing-slow' => OrderProgressPage(
        brand: _libyana,
        openPaymentPage: false,
        watcher: OrderWatcher(
          orders: dependencies.orders,
          vault: dependencies.vault,
          order: CardOrder.fromJson(
            fixtureOrder(status: 'fulfilling')
              ..['paid_at'] = DateTime.now()
                  .subtract(const Duration(minutes: 4))
                  .toIso8601String(),
          ),
        ),
      ),
      // The shelf, and two seconds later a late card's message drops in.
      'notice' => const CardsShell(),
      'refunded' => OrderProgressPage(
        brand: _libyana,
        watcher: OrderWatcher(
          orders: dependencies.orders,
          vault: dependencies.vault,
          order: CardOrder.fromJson(fixtureOrder(status: 'refunded')),
        ),
      ),
      'reveal' => RevealPage(
        order: CardOrder.fromJson(fixtureOrder()),
        brand: _libyana,
      ),
      'runner-biomes' => RunnerBiomeLab(
        border: int.tryParse(Uri.base.queryParameters['border'] ?? '') ?? 1,
      ),
      'splash' => SplashLab(run: Uri.base.queryParameters['run']),
      'card-pay' => CardPaymentPage(
        order: CardOrder.fromJson(
          fixtureOrder(
            id: 'order-new',
            status: 'awaiting_payment',
            nextAction: 'hosted_page',
          ),
        ),
      ),
      // Dafa's card page over the shelf, as the order opens it: `&url=` a
      // test payment's page (a made-up one shows Dafa's error page).
      'payment-page' => _PaymentPageHost(
        url: Uri.parse(
          Uri.base.queryParameters['url'] ??
              'https://localbankcards.dafa.ly/pay-1',
        ),
      ),
      'about' => const AboutPage(),
      'onboarding' => OnboardingPage(onDone: () {}),
      // The onboarding ending on «من أين سمعت عنا؟»: `onboarding-question`
      // walks there (tap through to see the step into it; `&slow=8` plays
      // it eight times slower), `heard-from` opens on it, `heard-from-link`
      // with a code the app holds from a followed flyer link.
      'onboarding-question' => OnboardingPage(
        askHeardFrom: true,
        onDone: () {},
      ),
      'heard-from' || 'heard-from-link' => OnboardingPage(
        askHeardFrom: true,
        startAsking: true,
        onDone: () {},
      ),
      // The same question in the sign-in sheet, for a new customer.
      'sign-in-heard-from' => const _SheetHost(
        sheet: SignInSheet(askFirst: true),
      ),
      // The credit a campaign gave: `&kind=creator|flyer|billboard|referral|ad`
      // and `&via=code|link` choose the reason.
      'reward' => _RewardHost(
        reward: CampaignReward.fromJson(
          fixtureReward(
            kind: Uri.base.queryParameters['kind'] ?? 'flyer',
            via: Uri.base.queryParameters['via'] ?? 'link',
            name:
                Uri.base.queryParameters['name'] ??
                switch (Uri.base.queryParameters['kind']) {
                  'creator' => 'أحمد',
                  'referral' || 'ad' => '',
                  _ => 'ملصق جامعة مصراتة',
                },
          ),
        ),
      ),
      'privacy' => const LegalPage(document: LegalDocument.privacy),
      'terms' => const LegalPage(document: LegalDocument.terms),
      _ => const CardsShell(),
    };
  }
}

/// [child] once the shelf is read: a page opened straight from the preview
/// would otherwise name its countries by code, as no app path ever shows.
class _AfterShelf extends StatefulWidget {
  const _AfterShelf({required this.child});

  final Widget child;

  @override
  State<_AfterShelf> createState() => _AfterShelfState();
}

class _AfterShelfState extends State<_AfterShelf> {
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    CardsScope.of(context).catalog.refresh().whenComplete(() {
      if (mounted) {
        setState(() => _ready = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? widget.child : const SizedBox.shrink();
}

/// A brand's page with its country sheet open over it (and searching for
/// [query], when given).
class _CountrySheetHost extends StatefulWidget {
  const _CountrySheetHost({required this.brand, this.query = ''});

  final CardBrand brand;
  final String query;

  @override
  State<_CountrySheetHost> createState() => _CountrySheetHostState();
}

class _CountrySheetHostState extends State<_CountrySheetHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final catalog = CardsScope.of(context).catalog;
      final codes = <String>{for (final i in widget.brand.items) i.country};
      await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => CountrySheet(
          options: [
            for (final code in codes)
              CountryOption(
                code: code,
                name: catalog.countryName(code),
                flag: catalog.countryFlag(code),
                available: widget.brand.items.any(
                  (i) => i.country == code && i.available,
                ),
              ),
          ],
          selected: widget.brand.openingCountry,
          recent: const ['HR', 'DE'],
          initialQuery: widget.query,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => BrandPage(brand: widget.brand);
}

class _SheetHost extends StatefulWidget {
  const _SheetHost({required this.sheet});

  final Widget sheet;

  @override
  State<_SheetHost> createState() => _SheetHostState();
}

class _SheetHostState extends State<_SheetHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => widget.sheet,
      );
    });
  }

  @override
  Widget build(BuildContext context) => const CardsShell();
}

class _PaymentPageHost extends StatefulWidget {
  const _PaymentPageHost({required this.url});

  final Uri url;

  @override
  State<_PaymentPageHost> createState() => _PaymentPageHostState();
}

class _PaymentPageHostState extends State<_PaymentPageHost> {
  final _settled = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => PaymentPageView.open(
        context,
        url: widget.url,
        changes: _settled,
        settled: () => _settled.value,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => const CardsShell();
}

class _RewardHost extends StatefulWidget {
  const _RewardHost({required this.reward});

  final CampaignReward reward;

  @override
  State<_RewardHost> createState() => _RewardHostState();
}

class _RewardHostState extends State<_RewardHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => showRewardSheet(context, widget.reward),
    );
  }

  @override
  Widget build(BuildContext context) => const CardsShell();
}

class _Board extends StatelessWidget {
  const _Board({this.topUps = false});

  /// The top-up's own screens instead of the app's main ones.
  final bool topUps;

  @override
  Widget build(BuildContext context) {
    const topUpFrames = <(String, String, bool)>[
      ('حسابات محفوظة', 'topup-saved', false),
      ('معرّف ومنطقة', 'topup-zone', false),
      ('معرّف وخادم', 'topup-server', false),
      ('تيليجرام', 'topup-telegram', false),
      ('ستيم', 'topup-steam', false),
      ('هدية ستيم', 'topup-gift', false),
      ('الدفع', 'topup-checkout', false),
      ('نشحن الحساب', 'topup-preparing', false),
      ('تمّ الشحن', 'topup-done', false),
      ('الإيصال', 'topup-receipt', false),
      ('لم يكتمل', 'topup-refunded', false),
      ('شحن · داكن', 'topup-saved', true),
      ('تمّ الشحن · داكن', 'topup-done', true),
    ];
    const appFrames = <(String, String, bool)>[
      ('الرئيسية', 'home', false),
      ('الكرت', 'brand', false),
      ('الشراء', 'checkout', false),
      ('رمز المحفظة', 'wallet-code', false),
      ('الكرت جاهز', 'reveal', false),
      ('كروتي', 'my-cards', false),
      ('حسابي', 'account', false),
      ('الدخول', 'sign-in-code', false),
      ('الرئيسية · داكن', 'home', true),
      ('الكرت جاهز · داكن', 'reveal', true),
    ];
    final frames = topUps ? topUpFrames : appFrames;
    return Scaffold(
      backgroundColor: const Color(0xFFE9ECEA),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Wrap(
          spacing: 32,
          runSpacing: 32,
          children: [
            for (final (label, screen, dark) in frames)
              _PhoneFrame(
                label: label,
                dark: dark,
                child: PreviewSurface(screen: screen),
              ),
          ],
        ),
      ),
    );
  }
}

/// A 390 × 844 phone with its own navigator, so sheets open inside it.
class _PhoneFrame extends StatelessWidget {
  const _PhoneFrame({
    required this.label,
    required this.child,
    this.dark = false,
  });

  final String label;
  final Widget child;
  final bool dark;

  static const Size size = Size(390, 844);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Container(
          width: size.width,
          height: size.height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(36),
            border: Border.all(color: const Color(0xFF101828), width: 6),
          ),
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              size: size,
              padding: const EdgeInsets.only(top: 44, bottom: 24),
              viewPadding: const EdgeInsets.only(top: 44, bottom: 24),
            ),
            child: Theme(
              data: dark ? CardsTheme.dark() : CardsTheme.light(),
              child: Navigator(
                onGenerateRoute: (_) =>
                    MaterialPageRoute(builder: (_) => child),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// `&duo=1`: the system column the iPhone Duo keeps down its right edge
/// (closed, and open on its side), for a browser sized as that screen:
/// 466 x 678 closed, 951 x 669 open on its side. The real column is the
/// system's: confirm on the simulator.
class _DuoColumn extends StatelessWidget {
  const _DuoColumn({required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!on) {
      return child;
    }
    const column = EdgeInsets.only(right: 88);
    final view = MediaQueryData.fromView(View.of(context));
    return MediaQuery(
      data: view.copyWith(padding: column, viewPadding: column),
      child: child,
    );
  }
}

/// The eSIM pages' phone, in a browser that has none.
class _PreviewPhone extends EsimDevice {
  const _PreviewPhone(this.kind);

  final String kind;

  @override
  Future<EsimDeviceFacts> facts() async => EsimDeviceFacts(
    platform: 'ios',
    model: 'iPhone13,2',
    osVersion: '18.0',
    supportsEsim: kind != 'none',
    simulator: false,
    directInstall: kind != 'old',
  );

  @override
  Future<bool> install(String url) async => true;
}

/// A brand of the shelf for the badge board: [key] picks which preview offer
/// covers it, the rest what it wears of its own.
CardBrand _boardBrand(
  String key,
  String name,
  String category, {
  String platform = '',
  bool webOnly = false,
  String badge = '',
  bool available = true,
  bool promo = false,
}) => CardBrand.fromJson({
  'key': key,
  'name': name,
  'category': category,
  'platform': platform,
  'web_only': webOnly,
  'badge': badge,
  'logo': '',
  'items': [
    {
      'key': '$key-x',
      'label': '10',
      'face_value': '10',
      'face_currency': 'USD',
      'price': '30.00',
      'retail_price': '30.00',
      if (promo) 'regular_price': '33.00',
      if (promo) 'promo': {'badge': 'عرض'},
      'available': available,
    },
  ],
});

/// What a shelf tile shows for every pairing of its badges: an offer (each
/// kind), the platform a game is played on, «على الموقع», the brand's own
/// badge or a promotion, and «غير متوفر».
class _BadgeBoard extends StatelessWidget {
  const _BadgeBoard();

  static final _cases = <(String, CardBrand)>[
    ('عرض نسبة', _boardBrand('lnet', 'ليبيا للاتصالات', 'internet')),
    ('عرض + منصة', _boardBrand('pubg', 'ببجي', 'gaming', platform: 'steam')),
    (
      'عرض طويل + منصة',
      _boardBrand('almadar', 'المدار', 'telecom', platform: 'xbox'),
    ),
    (
      'عرض متدرج + منصة',
      _boardBrand('apple', 'آيتونز', 'gift_cards', platform: 'ea'),
    ),
    (
      'عرض + شارة العلامة',
      _boardBrand('libyana', 'ليبيانا', 'telecom', badge: 'الأكثر طلباً'),
    ),
    (
      'على الموقع + منصة',
      _boardBrand(
        'wo-steam',
        'ستيم',
        'game_keys',
        platform: 'steam',
        webOnly: true,
      ),
    ),
    (
      'على الموقع + عرض',
      _boardBrand('lnet', 'ليبيا للاتصالات', 'internet', webOnly: true),
    ),
    (
      'ترويج + منصة',
      _boardBrand(
        'promo-x',
        'فورزا',
        'game_keys',
        platform: 'xbox',
        promo: true,
      ),
    ),
    (
      'منصة فقط',
      _boardBrand('plain', 'GTA V', 'game_keys', platform: 'rockstar'),
    ),
    (
      'غير متوفر + عرض',
      _boardBrand('lnet', 'ليبيا للاتصالات', 'internet', available: false),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget grid(double tile) => Wrap(
      spacing: 16,
      runSpacing: 20,
      children: [
        for (final (label, brand) in _cases)
          SizedBox(
            width: tile,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelMedium),
                const SizedBox(height: 6),
                BrandTile(brand: brand),
              ],
            ),
          ),
      ],
    );
    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('بلاطة الهاتف (164)', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            grid(164),
            const SizedBox(height: 32),
            Text('بلاطة سطح المكتب (200)', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            grid(200),
          ],
        ),
      ),
    );
  }
}

/// The networks the bundle concept recharges.
List<CardBrand> _bundleNetworks() => [
  _fixtureBrand('libyana'),
  _fixtureBrand('almadar'),
  _boardBrand('ltt', 'LTT', 'telecom'),
];

/// The screens that open with saved payments.
const _savedPayments = {'saved-payments', 'checkout-saved', 'payer-change'};

const _sadad = PaymentMethod(
  key: 'dafa_sadad',
  provider: 'sadad',
  name: 'سداد',
  kind: 'otp',
  payer: 'phone',
  birthYear: true,
);

MemoryPayerVault _previewPayers() => MemoryPayerVault(const [
  SavedPayer(
    method: 'dafa_sadad',
    provider: 'sadad',
    methodName: 'سداد',
    payer: '0912345678',
    birthYear: '1990',
    kind: 'phone',
  ),
  SavedPayer(
    method: 'dafa_edfali',
    provider: 'edfali',
    methodName: 'إدفعلي',
    payer: '0925550147',
    kind: 'phone',
  ),
  SavedPayer(
    method: 'dafa_yussor_pay',
    provider: 'yussor-pay',
    methodName: 'يسر باي',
    payer: '6281940012347730',
    kind: 'card',
  ),
]);

/// A screen that opens [open]'s dialog over the shelf as it loads.
class _DialogHost extends StatefulWidget {
  const _DialogHost({required this.open});

  final Future<Object?> Function(BuildContext context) open;

  @override
  State<_DialogHost> createState() => _DialogHostState();
}

class _DialogHostState extends State<_DialogHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.open(context));
  }

  @override
  Widget build(BuildContext context) => const CardsShell();
}
