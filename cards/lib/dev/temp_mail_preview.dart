// Dev-only preview of the «بريد مؤقت» concept (safe to delete): a separate
// web entrypoint, never imported by lib/main.dart, so it does not ship.
//
//   make cards-temp-mail-preview, then ?screen=board | home | welcome |
//   waiting | inbox | message | expired ; &theme=dark for dark.
//
// `home` is the whole walk: the shelf, its banner, the box, an address made,
// the code arriving six seconds later, and the message opened.
import 'package:flutter/material.dart';

import '../src/app.dart';
import '../src/design/cards_theme.dart';
import 'cards_fixtures.dart';
import 'temp_mail_concept.dart';

void main() {
  final query = Uri.base.queryParameters;
  final dependencies = fixtureDependencies();
  dependencies.settings.setLanguage('ar');
  final dark = query['theme'] == 'dark';
  final screen = query['screen'] ?? 'board';
  runApp(
    CardsApp(
      dependencies: dependencies,
      home: Theme(
        data: dark ? CardsTheme.dark() : CardsTheme.light(),
        child: screen == 'board'
            ? const _Board()
            : TempMailSurface(screen: screen),
      ),
    ),
  );
}

/// One state of the concept by name.
class TempMailSurface extends StatefulWidget {
  const TempMailSurface({super.key, required this.screen});

  final String screen;

  @override
  State<TempMailSurface> createState() => _TempMailSurfaceState();
}

class _TempMailSurfaceState extends State<TempMailSurface> {
  late final TempInbox _inbox = switch (widget.screen) {
    'waiting' => TempInbox(stage: TempMailStage.live, script: false),
    'inbox' => TempInbox(stage: TempMailStage.live, messages: sampleMessages()),
    'expired' => TempInbox(stage: TempMailStage.expired),
    _ => TempInbox(),
  };

  @override
  void dispose() {
    _inbox.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (widget.screen) {
    'home' => TempMailShelfConcept(inbox: _inbox),
    'message' => TempMessagePage(message: sampleMessages().first),
    _ => TempMailPage(inbox: _inbox),
  };
}

class _Board extends StatelessWidget {
  const _Board();

  @override
  Widget build(BuildContext context) {
    const frames = <(String, String, bool)>[
      ('١ · الرئيسية', 'home', false),
      ('٢ · أول مرة', 'welcome', false),
      ('٣ · بانتظار الرمز', 'waiting', false),
      ('٤ · وصلت الرسائل', 'inbox', false),
      ('٥ · الرسالة والرمز', 'message', false),
      ('٦ · انتهى العنوان', 'expired', false),
      ('الرسائل · داكن', 'inbox', true),
      ('الرسالة · داكن', 'message', true),
    ];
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
                child: TempMailSurface(screen: screen),
              ),
          ],
        ),
      ),
    );
  }
}

/// A 390 × 844 phone with its own navigator, so pages push inside it.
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
