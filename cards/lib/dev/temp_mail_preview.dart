// Dev-only preview of «بريد مؤقت» (safe to delete): a separate web
// entrypoint, never imported by lib/main.dart, so it does not ship. It runs
// the REAL app on a fixture relay and an in-memory mail.tm
// (mail_tm_fixtures.dart), so every page is the one that ships.
//
//   make cards-temp-mail-preview, then ?screen= walk | home | home-box |
//   home-live (a code on the banner) |
//   welcome | waiting | inbox | message | link | ended | busy | notice | web
//   ; &theme=dark for dark, &duo=1 for the iPhone Duo's side column (browser
//   466 x 678 closed, 951 x 669 open on its side).
//
// Open every screen from the root (`/?screen=inbox`): the debug web server
// cannot boot the app from a deeper path, and each screen brings its own
// link. (No board: every app on one page would follow the one address.)
//
// `walk` is the whole thing live: the shelf, its banner, a box made in a
// tap, and a code arriving six seconds after the address was made.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import '../src/app.dart';
import '../src/data/api/mail_tm_api.dart';
import '../src/data/vault/temp_mail_vault.dart';
import '../src/features/links/cards_link.dart';
import '../src/features/links/link_inbox.dart';
import '../src/features/temp_mail/temp_mail_model.dart';
import 'cards_fixtures.dart';
import 'duo_column.dart';
import 'mail_tm_fixtures.dart';

void main() {
  // Like the app: /mail, not /#/mail, so a box's page opens from its address.
  usePathUrlStrategy();
  final query = Uri.base.queryParameters;
  final dark = query['theme'] == 'dark';
  final screen = query['screen'] ?? 'walk';
  runApp(
    DuoColumn(
      on: query['duo'] != null,
      child: TempMailSurface(screen: screen, dark: dark),
    ),
  );
}

/// One state of the box by name: the real app, opened where that state
/// shows, with the box brought there by script.
class TempMailSurface extends StatefulWidget {
  const TempMailSurface({super.key, required this.screen, this.dark = false});

  final String screen;
  final bool dark;

  @override
  State<TempMailSurface> createState() => _TempMailSurfaceState();
}

class _TempMailSurfaceState extends State<TempMailSurface> {
  final _fake = FakeMailTm();
  late final TempMail _mail = widget.screen == 'web'
      ? TempMail(
          api: MailTmApi(client: _fake.client),
          vault: MemoryTempMailVault(),
          available: false,
          followLifecycle: false,
        )
      : _fake.box();
  final _links = LinkInbox();
  Timer? _script;

  String get _start => switch (widget.screen) {
    'home' || 'home-box' || 'home-live' || 'notice' || 'walk' => '/',
    _ => '/mail',
  };

  @override
  void initState() {
    super.initState();
    // After the first frame: the app reads the page's own address
    // (`/?screen=…`, the shelf) as it starts, and that would replace it.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _links.deliver(CardsLink.parse(Uri.parse(_start))),
    );
    unawaited(_stage());
  }

  Future<void> _stage() async {
    final now = DateTime.now();
    switch (widget.screen) {
      case 'waiting' || 'home-box':
        await _mail.create();
      case 'home-live' || 'inbox' || 'message' || 'link':
        await _mail.create();
        if (widget.screen != 'home-live') {
          // Once the box's page is up (a slow first start can take seconds):
          // mail that lands while it shows is not announced, as in the app.
          for (var i = 0; i < 50 && !(_mail.onScreen?.call() ?? false); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
        }
        _fake
          ..deliverCanva(at: now.subtract(const Duration(minutes: 23)))
          ..deliverDiscord(at: now.subtract(const Duration(minutes: 9)))
          ..deliverInstagram(at: now.subtract(const Duration(minutes: 1)));
        await _mail.refresh();
        final shown = _mail.messages;
        if (shown.length > 1) {
          _mail.markRead(shown.last);
        }
        if (widget.screen == 'message' || widget.screen == 'link') {
          final open = widget.screen == 'message' ? 'Instagram' : 'Discord';
          final id = shown.firstWhere((m) => m.from.name == open).id;
          _links.deliver(MailLink(message: id));
        }
      case 'ended':
        await _mail.create();
        await _mail.delete();
      case 'busy':
        _fake.createStatus = 429;
        await _mail.create();
      case 'notice':
        await _mail.create();
        _script = Timer(const Duration(seconds: 2), _fake.deliverInstagram);
      case 'walk':
        _mail.addListener(_arriveAfterMaking);
    }
  }

  /// The walk: once an address is made, a site's code lands six seconds
  /// later, as a real sign-up's would.
  void _arriveAfterMaking() {
    if (_mail.box != null && _script == null) {
      _script = Timer(const Duration(seconds: 6), _fake.deliverInstagram);
    }
  }

  @override
  void dispose() {
    _script?.cancel();
    _mail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CardsApp(
    themeMode: widget.dark ? ThemeMode.dark : ThemeMode.light,
    dependencies: fixtureDependencies(
      esim: true,
      links: _links,
      tempMail: _mail,
    )..settings.setLanguage('ar'),
  );
}
