import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/l10n/generated/app_localizations.dart';
import 'package:pointy_cards/src/core/money.dart';
import 'package:pointy_cards/src/data/models/order.dart';
import 'package:pointy_cards/src/features/checkout/payer_dialog.dart';

/// With the keyboard up, the payer dialog's content must scroll, not slide
/// under its actions: on Sadad the "remember" row was drawn under «إلغاء».
void main() {
  const methods = [
    PaymentMethod(
      key: 'sadad',
      provider: 'sadad',
      name: 'سداد',
      kind: 'otp',
      payer: 'phone',
      birthYear: true,
    ),
    PaymentMethod(
      key: 'tadawul',
      provider: 'tadawul',
      name: 'تداول',
      kind: 'otp',
      payer: 'card',
      birthYear: false,
    ),
  ];

  for (final method in methods) {
    testWidgets('${method.key}: actions never cover the remember row', (
      tester,
    ) async {
      // A small phone with the keyboard taking half the screen.
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showPayerDialog(
                  context,
                  method: method,
                  amount: const Money(1030),
                  phone: '0917343924',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final remember = find.byType(CheckboxListTile);
      await tester.ensureVisible(remember);
      await tester.pumpAndSettle();
      final row = tester.getRect(remember);
      for (final button in [TextButton, FilledButton]) {
        final rect = tester.getRect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(button),
          ),
        );
        expect(rect.overlaps(row), isFalse, reason: '$button over the row');
      }
      // The row is the thing a tap lands on, not a button above it.
      await tester.tap(remember);
      await tester.pump();
      expect(tester.widget<CheckboxListTile>(remember).value, isFalse);
    });
  }
}
