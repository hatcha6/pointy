import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/dev/mail_tm_fixtures.dart';
import 'package:pointy_cards/src/app.dart';
import 'package:pointy_cards/src/data/api/mail_tm_api.dart';
import 'package:pointy_cards/src/data/models/temp_mail.dart';
import 'package:pointy_cards/src/data/vault/temp_mail_vault.dart';
import 'package:pointy_cards/src/features/links/cards_link.dart';
import 'package:pointy_cards/src/features/links/link_inbox.dart';
import 'package:pointy_cards/src/features/temp_mail/mail_message_page.dart';
import 'package:pointy_cards/src/features/temp_mail/sender_mark.dart';
import 'package:pointy_cards/src/features/temp_mail/temp_mail_model.dart';
import 'package:pointy_cards/src/features/temp_mail/temp_mail_entry.dart';
import 'package:pointy_cards/src/features/temp_mail/temp_mail_page.dart';

/// The box's clock, moved by hand alongside the test's own.
class _Clock {
  DateTime now = DateTime(2026, 12, 8, 10);
  DateTime call() => now;
}

/// What the app copied, read back.
String? _copied;

void _watchClipboard(WidgetTester tester) {
  _copied = null;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        _copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    },
  );
}

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Frames for [seconds], without waiting for the inbox's breathing dot to
/// stop (it never does while the box listens).
Future<void> _wait(WidgetTester tester, [double seconds = 1]) async {
  for (var i = 0; i < (seconds * 10).ceil(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The app opened on [address], with [mail] as its box.
Future<LinkInbox> _open(
  WidgetTester tester,
  TempMail mail, {
  String address = '/mail',
}) async {
  await _phone(tester);
  _watchClipboard(tester);
  final links = LinkInbox(initial: CardsLink.parse(Uri.parse(address)));
  await tester.pumpWidget(
    CardsApp(
      dependencies: fixtureDependencies(links: links, tempMail: mail),
    ),
  );
  await _wait(tester, 2);
  return links;
}

/// Ends the app and the box, so no timer of theirs outlives the test.
Future<void> _close(WidgetTester tester, TempMail mail) async {
  await tester.pumpWidget(const SizedBox());
  mail.dispose();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => SenderMark.fetchIcons = false);
  tearDown(() => SenderMark.fetchIcons = !kIsWeb);

  test('/mail and /mail/<id> are the box and one mail in it', () {
    expect(CardsLink.parse(Uri.parse('/mail')), const MailLink());
    expect(
      CardsLink.parse(Uri.parse('/mail/m7')),
      const MailLink(message: 'm7'),
    );
    expect(const MailLink(message: 'm7').location, '/mail/m7');
  });

  testWidgets('an address is made in a tap, and a code arrives on its own', (
    tester,
  ) async {
    final fake = FakeMailTm();
    final clock = _Clock();
    final mail = fake.box(clock: clock.call);
    await _open(tester, mail);

    expect(find.text('بريد مؤقت في ثانية'), findsOneWidget);
    expect(find.text('mail.tm'), findsOneWidget, reason: 'the link back');
    await tester.ensureVisible(find.text('أنشئ عنواناً'));
    await tester.pump();
    await tester.tap(find.text('أنشئ عنواناً'));
    await _wait(tester, 2);

    final box = mail.box!;
    expect(box.address, endsWith('@dcpa.net'));
    expect(find.text(box.address), findsOneWidget);
    expect(find.text('بانتظار أول رسالة…'), findsOneWidget);
    expect(find.text('يبقى 60 دقيقة'), findsOneWidget);

    await tester.tap(find.text('نسخ العنوان'));
    await _wait(tester);
    expect(_copied, box.address);
    expect(find.text('تم النسخ'), findsOneWidget);

    // The site sends its mail: the live feed announces it, the inbox reads.
    fake.deliverInstagram(at: clock.now);
    await _wait(tester, 2);
    expect(find.text('Instagram'), findsOneWidget);
    expect(find.textContaining('482913'), findsWidgets);
    // The page is in front: no banner over it.
    expect(find.text('نسخ'), findsNothing);

    // The code copies straight from the inbox.
    await tester.tap(find.textContaining('الرمز'));
    await _wait(tester);
    expect(_copied, '482913');
    expect(find.textContaining('نُسخ الرمز'), findsOneWidget);

    await _close(tester, mail);
  });

  testWidgets('a mail opened shows its code, its link and its text', (
    tester,
  ) async {
    final fake = FakeMailTm();
    final mail = fake.box();
    await _open(tester, mail);
    await mail.create();
    fake.deliverDiscord();
    await _wait(tester, 2);

    await tester.tap(find.text('Discord'));
    await _wait(tester, 2);
    expect(find.byType(MailMessagePage), findsOneWidget);
    expect(find.text('فتح رابط التفعيل'), findsOneWidget);
    expect(find.textContaining('Thanks for registering'), findsOneWidget);
    // Privacy and unsubscribe are not links worth listing.
    expect(find.text('روابط في الرسالة'), findsNothing);
    expect(find.text('رمز التفعيل'), findsNothing);
    expect(mail.unread, 0);

    await _close(tester, mail);
  });

  testWidgets('a mail arriving elsewhere in the app drops in with «نسخ»', (
    tester,
  ) async {
    final fake = FakeMailTm();
    final mail = fake.box();
    await _open(tester, mail, address: '/');
    await mail.create();
    await _wait(tester);

    fake.deliverCanva();
    await _wait(tester, 2);
    expect(find.text('Canva'), findsOneWidget);
    expect(find.textContaining('7351'), findsWidgets);
    await tester.tap(find.text('نسخ'));
    await _wait(tester);
    expect(_copied, '7351');

    // The banner's own tap opens the mail itself.
    fake.deliverInstagram();
    await _wait(tester, 2);
    await tester.tap(find.text('Instagram'));
    await _wait(tester, 3);
    expect(find.byType(TempMailPage, skipOffstage: false), findsOneWidget);
    expect(find.byType(MailMessagePage), findsOneWidget);
    expect(find.text('رمز التفعيل'), findsOneWidget);

    await _close(tester, mail);
  });

  testWidgets('a code that came is copied from the shelf\'s banner', (
    tester,
  ) async {
    final fake = FakeMailTm();
    final mail = fake.box();
    await _open(tester, mail, address: '/');
    final banner = find.byType(TempMailBanner);
    expect(
      find.descendant(of: banner, matching: find.text('482 913')),
      findsOneWidget,
      reason: 'the sample on the slip, before there is a box',
    );

    await mail.create();
    fake.deliverInstagram();
    await _wait(tester, 2);
    expect(
      find.descendant(of: banner, matching: find.text('رمز من Instagram')),
      findsOneWidget,
    );
    final copy = find.descendant(of: banner, matching: find.text('نسخ الرمز'));
    await tester.ensureVisible(copy);
    await tester.pump();
    await tester.tap(copy);
    await _wait(tester, 2);
    expect(_copied, '482913');
    // Seen: the banner is back to the box.
    expect(
      find.descendant(of: banner, matching: find.text('عنوانك المؤقت يعمل')),
      findsOneWidget,
    );

    await _close(tester, mail);
  });

  testWidgets('the box is deleted when its hour is up', (tester) async {
    final fake = FakeMailTm();
    final clock = _Clock();
    final mail = fake.box(clock: clock.call);
    await _open(tester, mail);
    await mail.create();
    await _wait(tester);

    clock.now = clock.now.add(MailBox.lifetime);
    await tester.pump(MailBox.lifetime);
    await _wait(tester);
    expect(mail.stage, TempMailStage.ended);
    expect(fake.calls, contains(startsWith('DELETE /accounts/')));
    expect(find.text('انتهى هذا العنوان'), findsOneWidget);
    expect(await mail.vault.read(), isNull);

    await _close(tester, mail);
  });

  testWidgets('a busy mail.tm says try again in a minute, never red', (
    tester,
  ) async {
    final fake = FakeMailTm(createStatus: 429);
    final mail = fake.box();
    await _open(tester, mail);
    await tester.ensureVisible(find.text('أنشئ عنواناً'));
    await tester.pump();
    await tester.tap(find.text('أنشئ عنواناً'));
    await _wait(tester, 3);
    expect(mail.stage, TempMailStage.none);
    expect(find.text('الخدمة مشغولة الآن. حاول بعد دقيقة.'), findsOneWidget);
    // Waited out once before giving up.
    expect(fake.calls.where((c) => c == 'POST /accounts'), hasLength(2));

    await _close(tester, mail);
  });

  testWidgets('a box whose hour ran out while the app was closed is deleted', (
    tester,
  ) async {
    final fake = FakeMailTm();
    final clock = _Clock();
    final vault = MemoryTempMailVault();
    final made = clock.now.subtract(const Duration(hours: 2));
    await vault.write(
      jsonEncode({
        'box': MailBox(
          id: 'old',
          address: 'noor.ab12@dcpa.net',
          password: 'p',
          token: 't',
          createdAt: made,
          expiresAt: made.add(MailBox.lifetime),
        ).toJson(),
        'read': <String>[],
      }),
    );
    final mail = TempMail(
      api: MailTmApi(client: fake.client),
      vault: vault,
      clock: clock.call,
      followLifecycle: false,
    );
    await _open(tester, mail);
    expect(mail.stage, TempMailStage.ended);
    expect(fake.calls, contains('DELETE /accounts/old'));
    expect(await vault.read(), isNull);

    await _close(tester, mail);
  });

  testWidgets('the web app sends people to the phone app', (tester) async {
    final mail = TempMail(
      api: MailTmApi(client: FakeMailTm().client),
      vault: MemoryTempMailVault(),
      available: false,
      followLifecycle: false,
    );
    await _open(tester, mail);
    expect(find.text('البريد المؤقت في التطبيق'), findsOneWidget);
    expect(find.text('أنشئ عنواناً'), findsNothing);

    await _close(tester, mail);
  });

  testWidgets('a dropped live feed reconnects and catches up', (tester) async {
    final fake = FakeMailTm();
    final mail = fake.box();
    await _open(tester, mail);
    await mail.create();
    await _wait(tester);
    final reads = fake.calls.where((c) => c == 'GET /messages').length;

    // The connection drops; a mail lands before it is back.
    fake.dropFeeds();
    fake.deliverCanva();
    await _wait(tester, 3);
    expect(fake.calls.where((c) => c == 'GET /messages').length, reads + 1);
    expect(find.text('Canva'), findsOneWidget);

    await _close(tester, mail);
  });
}
