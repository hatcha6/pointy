import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/l10n/generated/app_localizations.dart';
import 'package:pointy_cards/src/shared/otp_code_formatter.dart';
import 'package:pointy_cards/src/shared/pin_boxes.dart';

void main() {
  /// The phone's clipboard: [text] in it, or nothing.
  void clipboard(WidgetTester tester, String? text) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.hasStrings' => {'value': text != null},
        'Clipboard.getData' => text == null ? null : {'text': text},
        _ => null,
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  Future<List<String>> pump(
    WidgetTester tester, {
    required TextEditingController controller,
    double room = 340,
    bool enabled = true,
  }) async {
    final changes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: room,
              child: PinBoxes(
                controller: controller,
                enabled: enabled,
                onChanged: changes.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return changes;
  }

  TextEditingController code([String text = '']) {
    final controller = TextEditingController(text: text);
    addTearDown(controller.dispose);
    return controller;
  }

  List<double> widths(WidgetTester tester) => [
    for (final box in find.byType(AnimatedContainer).evaluate())
      tester.getSize(find.byWidget(box.widget)).width,
  ];

  group('otpDigits', () {
    test('Arabic-Indic, Persian and full-width digits are digits', () {
      expect(otpDigits('١٢٣٤٥٦', 6), '123456');
      expect(otpDigits('۱۲۳۴۵۶', 6), '123456');
      expect(otpDigits('１２３４５６', 6), '123456');
    });

    test('a whole message pasted gives the code in it', () {
      expect(otpDigits('رمز الدخول إلى دفتر كروت: 482913', 6), '482913');
      expect(otpDigits('رمزك ٤٨٢٩١٣ صالح لمدة 5 دقائق', 6), '482913');
      expect(otpDigits('482 913', 6), '482913');
      expect(otpDigits('Your code is 4829 13.', 6), '482913');
    });

    test('a code arriving on top of what was there replaces it', () {
      // iOS fills the code from Messages after two digits were typed.
      expect(otpDigits('12482913', 6, before: '12'), '482913');
      // A code inserted twice.
      expect(otpDigits('482913482913', 6, before: ''), '482913');
      // A new message pasted onto a full, wrong code.
      expect(otpDigits('111111 رمزك 482913', 6, before: '111111'), '482913');
    });

    test('typing past the end changes nothing', () {
      expect(otpDigits('4829137', 6, before: '482913'), '482913');
    });
  });

  group('the field', () {
    testWidgets('typed digits fill the boxes and are told', (tester) async {
      clipboard(tester, null);
      final controller = code();
      final changes = await pump(tester, controller: controller);
      await tester.enterText(find.byType(TextField), '48');
      await tester.pump();
      expect(controller.text, '48');
      expect(find.text('4'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(changes.last, '48');
    });

    testWidgets('an Arabic number pad types the code', (tester) async {
      clipboard(tester, null);
      final controller = code();
      final changes = await pump(tester, controller: controller);
      await tester.enterText(find.byType(TextField), '٤٨٢٩١٣');
      await tester.pump();
      expect(controller.text, '482913');
      expect(changes.last, '482913');
    });

    testWidgets('the code filled in from Messages replaces digits typed', (
      tester,
    ) async {
      clipboard(tester, null);
      final controller = code();
      final changes = await pump(tester, controller: controller);
      await tester.enterText(find.byType(TextField), '12');
      await tester.enterText(find.byType(TextField), '12482913');
      await tester.pump();
      expect(controller.text, '482913');
      expect(changes.last, '482913');
    });

    testWidgets('the field is the oneTimeCode the system fills in', (
      tester,
    ) async {
      clipboard(tester, null);
      await pump(tester, controller: code());
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.autofillHints, [AutofillHints.oneTimeCode]);
      expect(field.keyboardType, TextInputType.number);
      // Interactive, or the system has no menu to paste from.
      expect(field.enableInteractiveSelection, isTrue);
    });

    testWidgets('the field lies over every box, so any tap reaches it', (
      tester,
    ) async {
      clipboard(tester, null);
      await pump(tester, controller: code());
      final field = tester.getRect(find.byType(TextField));
      for (final box in find.byType(AnimatedContainer).evaluate()) {
        final rect = tester.getRect(find.byWidget(box.widget));
        expect(field.contains(rect.topLeft), isTrue);
        expect(field.contains(rect.bottomRight - const Offset(1, 1)), isTrue);
      }
    });

    testWidgets('a tap between the digits keeps the caret after the last', (
      tester,
    ) async {
      clipboard(tester, null);
      final controller = code();
      await pump(tester, controller: controller);
      await tester.enterText(find.byType(TextField), '4829');
      controller.selection = const TextSelection.collapsed(offset: 1);
      await tester.pump();
      expect(controller.selection, const TextSelection.collapsed(offset: 4));
    });

    testWidgets('a long press offers the system paste, and it pastes', (
      tester,
    ) async {
      clipboard(tester, 'رمزك 482913');
      final controller = code();
      final changes = await pump(tester, controller: controller);
      await tester.longPress(find.byType(TextField));
      await tester.pumpAndSettle();
      // Flutter's own menu in a test; the system's on a phone.
      await tester.tap(find.text('لصق').last);
      await tester.pumpAndSettle();
      expect(controller.text, '482913');
      expect(changes.last, '482913');
    });
  });

  group('the paste button', () {
    testWidgets('pastes the code out of a copied message', (tester) async {
      clipboard(tester, 'رمز الدخول إلى دفتر كروت: 482913');
      final controller = code();
      final changes = await pump(tester, controller: controller);
      await tester.tap(find.text('لصق الرمز'));
      await tester.pumpAndSettle();
      expect(controller.text, '482913');
      expect(changes, ['482913']);
      // Complete: nothing left to paste.
      expect(find.text('لصق الرمز'), findsNothing);
    });

    testWidgets('shows only while the clipboard holds text', (tester) async {
      clipboard(tester, null);
      await pump(tester, controller: code());
      expect(find.text('لصق الرمز'), findsNothing);
    });

    testWidgets('a clipboard with no digits says so', (tester) async {
      clipboard(tester, 'مرحبا');
      final controller = code();
      final changes = await pump(tester, controller: controller);
      await tester.tap(find.text('لصق الرمز'));
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(changes, isEmpty);
      expect(find.textContaining('لا يوجد رمز في الحافظة'), findsOneWidget);
    });

    testWidgets('a refused read says so instead of doing nothing', (
      tester,
    ) async {
      clipboard(tester, '482913');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => switch (call.method) {
          'Clipboard.hasStrings' => {'value': true},
          'Clipboard.getData' => throw PlatformException(code: 'paste_fail'),
          _ => null,
        },
      );
      await pump(tester, controller: code());
      await tester.tap(find.text('لصق الرمز'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('a disabled field offers no paste', (tester) async {
      clipboard(tester, '482913');
      await pump(tester, controller: code(), enabled: false);
      expect(find.text('لصق الرمز'), findsNothing);
    });
  });

  group('the boxes', () {
    testWidgets('six full boxes where there is room', (tester) async {
      clipboard(tester, null);
      await pump(tester, controller: code('12'));
      expect(widths(tester), everyElement(46));
    });

    testWidgets('all six still fit the narrowest phone, narrower', (
      tester,
    ) async {
      clipboard(tester, null);
      // 320 wide, less the sheet's margins. An overflow fails the test too.
      await pump(tester, controller: code('12'), room: 272);
      final boxes = widths(tester);
      expect(boxes, hasLength(6));
      expect(boxes, everyElement(lessThan(46)));
      expect(boxes, everyElement(greaterThan(32)));
    });
  });
}
