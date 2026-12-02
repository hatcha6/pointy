import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/src/app.dart';
import 'package:pointy_cards/src/data/models/order.dart';
import 'package:pointy_cards/src/features/card_payment/card_payment_model.dart';
import 'package:pointy_cards/src/features/card_payment/card_payment_page.dart';
import 'package:pointy_cards/src/features/card_payment/moamalat_client.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _card = CardDetails(
  number: '6395043835180860',
  expiryMonth: 1,
  expiryYear: 30,
  name: 'HATEM ALI',
);

/// Moamalat on a line that drops answers: each checkout it opens is a new
/// one, and the first charge is made at the bank but its answer is lost.
/// Charged again on the same checkout, it says the order is paid already,
/// as Moamalat does for a merchant reference it has taken.
class _LossyMoamalat extends FakeMoamalatClient {
  _LossyMoamalat({this.lose = 1});

  int lose;
  final opened = <MoamalatCheckout>[];
  final paidOn = <String>{};

  @override
  Future<MoamalatCheckout> open(CardSession session) async {
    final checkout = MoamalatCheckout(
      session: session,
      token: 'token-${opened.length}',
      merchantName: 'TEST',
      currency: 434,
    );
    opened.add(checkout);
    return checkout;
  }

  @override
  Future<ChargeStep> charge(
    MoamalatCheckout checkout,
    CardDetails card, {
    required Uri returnUrl,
    Map<String, String>? verification,
  }) async {
    charged.add(card);
    if (paidOn.contains(checkout.token)) {
      throw const MoamalatException(MoamalatClient.paidOrder);
    }
    paidOn.add(checkout.token);
    if (lose-- > 0) {
      throw const MoamalatException(-1);
    }
    return const ChargeDone({'SecureHash': 'F'});
  }

  /// Checkouts a charge went through on: more than one is a double charge.
  int get charges => paidOn.length;
}

/// Moamalat out of reach until [online].
class _OfflineAtFirst extends FakeMoamalatClient {
  bool online = false;

  @override
  Future<MoamalatCheckout> open(CardSession session) async {
    if (!online) {
      throw const MoamalatException(-1);
    }
    return super.open(session);
  }
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  final order = CardOrder.fromJson(
    fixtureOrder(
      id: 'order-new',
      status: 'awaiting_payment',
      nextAction: 'hosted_page',
    ),
  );

  test('a charge whose answer was lost is tried again on the same checkout, '
      'never charged twice', () async {
    final moamalat = _LossyMoamalat();
    final model = CardPaymentModel(
      orders: fixtureDependencies(moamalat: moamalat).orders,
      moamalat: moamalat,
      order: order,
    );
    await model.start();
    expect(model.stage, CardPaymentStage.form);

    await model.pay(_card);
    expect(model.stage, CardPaymentStage.form);
    expect(model.problem, CardPaymentProblem.network);
    expect(model.maybeCharged, isTrue);

    await model.pay(_card);
    expect(model.stage, CardPaymentStage.done);
    expect(moamalat.opened, hasLength(1));
    expect(moamalat.charges, 1);
    expect(model.maybeCharged, isFalse);
  });

  test('a lost connection while opening keeps the form, and paying opens '
      'the checkout then', () async {
    final moamalat = _OfflineAtFirst();
    final model = CardPaymentModel(
      orders: fixtureDependencies(moamalat: moamalat).orders,
      moamalat: moamalat,
      order: order,
    );
    await model.start();
    expect(model.stage, CardPaymentStage.form);
    expect(model.problem, CardPaymentProblem.network);

    moamalat.online = true;
    await model.pay(_card);
    expect(model.stage, CardPaymentStage.done);
  });

  test('a refusal on a try ends the doubt: the next try is a fresh '
      'checkout', () async {
    final moamalat = FakeMoamalatClient(decline: true);
    final model = CardPaymentModel(
      orders: fixtureDependencies(moamalat: moamalat).orders,
      moamalat: moamalat,
      order: order,
    );
    await model.start();
    await model.pay(_card);
    expect(model.problem, CardPaymentProblem.declined);
    expect(model.maybeCharged, isFalse);
  });

  testWidgets('closing the form after a lost answer follows the order, never '
      'calls it off', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final moamalat = _LossyMoamalat(lose: 99);
    final results = <CardPaymentResult>[];
    await tester.pumpWidget(
      CardsApp(
        dependencies: fixtureDependencies(moamalat: moamalat),
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async =>
                  results.add(await CardPaymentPage.open(context, order)),
              child: const Text('pay'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('pay'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '6395 0438 3518 0860');
    await tester.enterText(fields.at(1), '0130');
    await tester.enterText(fields.at(2), 'HATEM ALI');
    await tester.tap(find.textContaining('ادفع'));
    await tester.pumpAndSettle();
    expect(results, isEmpty);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(results, [CardPaymentResult.settled]);
  });
}
