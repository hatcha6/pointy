import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/dev/duo_column.dart';
import 'package:pointy_cards/dev/mail_tm_fixtures.dart';
import 'package:pointy_cards/src/app.dart';
import 'package:pointy_cards/src/features/esim/esim_entry.dart';
import 'package:pointy_cards/src/features/home/home_banners.dart';
import 'package:pointy_cards/src/features/temp_mail/sender_mark.dart';
import 'package:pointy_cards/src/features/temp_mail/temp_mail_entry.dart';
import 'package:pointy_cards/src/features/temp_mail/temp_mail_model.dart';

Future<void> _wait(WidgetTester tester, [double seconds = 1]) async {
  for (var i = 0; i < (seconds * 10).ceil(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The shelf on a screen [width] x [height], selling eSIMs, with [mail].
Future<void> _shelf(
  WidgetTester tester,
  TempMail mail, {
  double width = 390,
  double height = 844,
  bool duo = false,
}) async {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    DuoColumn(
      on: duo,
      child: CardsApp(
        dependencies: fixtureDependencies(esim: true, tempMail: mail),
      ),
    ),
  );
  await _wait(tester, 2);
  // The home list is lazy: on a short screen the slot is built on a scroll.
  await tester.scrollUntilVisible(
    find.byType(HomeBanners),
    200,
    scrollable: find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first,
  );
  await _wait(tester);
}

Future<void> _close(WidgetTester tester, TempMail mail) async {
  await tester.pumpWidget(const SizedBox());
  mail.dispose();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => SenderMark.fetchIcons = false);
  tearDown(() => SenderMark.fetchIcons = false);

  testWidgets('on a phone the two banners are one row, the box leading once '
      'it is open', (tester) async {
    final fake = FakeMailTm();
    final mail = fake.box();
    await _shelf(tester, mail);
    final esim = find.byType(EsimEntry);
    final box = find.byType(TempMailEntry, skipOffstage: false);
    expect(esim, findsOneWidget);
    expect(box, findsOneWidget);
    // One row: the same top, and the eSIM banner at the start (the right).
    expect(tester.getTopLeft(esim).dy, tester.getTopLeft(box).dy);
    expect(tester.getCenter(esim).dx, greaterThan(tester.getCenter(box).dx));

    await mail.create();
    await _wait(tester, 2);
    expect(
      tester.getCenter(box).dx,
      greaterThan(
        tester.getCenter(find.byType(EsimEntry, skipOffstage: false)).dx,
      ),
      reason: 'an open box is the errand of the moment',
    );

    await _close(tester, mail);
  });

  testWidgets('with width for both they stand side by side, one height', (
    tester,
  ) async {
    final fake = FakeMailTm();
    final mail = fake.box();
    await _shelf(tester, mail, width: 900, height: 700);
    final esim = tester.getRect(find.byType(EsimEntry));
    final box = tester.getRect(find.byType(TempMailEntry));
    expect(esim.top, box.top);
    expect(esim.height, box.height);
    expect(esim.overlaps(box), isFalse);

    await _close(tester, mail);
  });

  testWidgets('beside the iPhone Duo\'s column the row still lays out', (
    tester,
  ) async {
    final mail = FakeMailTm().box();
    await _shelf(tester, mail, width: 466, height: 678, duo: true);
    expect(tester.takeException(), isNull);
    final esim = find.byType(EsimEntry);
    final box = find.byType(TempMailEntry, skipOffstage: false);
    expect(tester.getTopLeft(esim).dy, tester.getTopLeft(box).dy);
    expect(tester.getSize(esim).height, tester.getSize(box).height);
    await _close(tester, mail);
  });
}
