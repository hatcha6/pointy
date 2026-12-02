import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/src/data/models/order.dart';
import 'package:pointy_cards/src/features/card_payment/bank_decline.dart';
import 'package:pointy_cards/src/features/card_payment/card_payment_model.dart';
import 'package:pointy_cards/src/features/card_payment/dafa_page_bridge.dart';
import 'package:pointy_cards/src/features/card_payment/moamalat_client.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _card = CardDetails(
  number: '6395043835180860',
  expiryMonth: 1,
  expiryYear: 30,
  name: 'HATEM ALI',
);

/// Moamalat out of reach for every charge.
class _Unreachable extends FakeMoamalatClient {
  @override
  Future<ChargeStep> charge(
    MoamalatCheckout checkout,
    CardDetails card, {
    required Uri returnUrl,
    Map<String, String>? verification,
  }) async => throw const MoamalatException(-1);
}

/// Moamalat refusing every charge with the bank's [text], until it is null.
class _RefusedWith extends FakeMoamalatClient {
  _RefusedWith(this.text);

  String? text;

  @override
  Future<ChargeStep> charge(
    MoamalatCheckout checkout,
    CardDetails card, {
    required Uri returnUrl,
    Map<String, String>? verification,
  }) async {
    final refusal = text;
    if (refusal != null) {
      throw MoamalatException(12, refusal);
    }
    return super.charge(checkout, card, returnUrl: returnUrl);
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

  group("Dafa's page", () {
    test('only its own page is touched', () {
      expect(
        DafaPageBridge.isDafaPage(
          Uri.parse('https://localbankcards.dafa.ly/p1'),
        ),
        isTrue,
      );
      expect(
        DafaPageBridge.isDafaPage(Uri.parse('https://npg.moamalat.net:6006/')),
        isFalse,
      );
    });

    test('reads what the script sends, and nothing else', () {
      final note = DafaPageBridge.read(
        '{"kind":"status_error","text":"حدث خطأ أثناء الاتصال ببوابة الدفع."}',
      );
      expect(note?.kind, 'status_error');
      expect(note?.text, 'حدث خطأ أثناء الاتصال ببوابة الدفع.');
      expect(DafaPageBridge.read('{"kind":"auto_open"}')?.text, '');
      expect(DafaPageBridge.read('{"kind":"steal","text":"x"}'), isNull);
      expect(DafaPageBridge.read('not json'), isNull);
      expect(DafaPageBridge.read('[1,2]'), isNull);
    });

    test('the script reports on the channel and presses «ادفع» once', () {
      const script = DafaPageBridge.script;
      expect(script, contains('${DafaPageBridge.channel}.postMessage'));
      expect(script, contains('ادفع'));
      expect(script, contains('pressed = true'));
      // Card and phone numbers are masked in the page itself.
      expect(script, contains('[0-9\\u0660-\\u0669]'));
    });
  });

  group("the bank's answer", () {
    test('is read in any spelling a bank uses', () {
      expect(BankDecline.of('Do Not Honour'), BankDecline.notHonoured);
      expect(BankDecline.of('DO NOT HONOR'), BankDecline.notHonoured);
      expect(BankDecline.of('05 - Do not honour'), BankDecline.notHonoured);
      expect(
        BankDecline.of('Insufficient Funds'),
        BankDecline.insufficientFunds,
      );
      expect(BankDecline.of('Expired Card'), BankDecline.expiredCard);
      expect(BankDecline.of('Invalid Card Number'), BankDecline.invalidCard);
      expect(
        BankDecline.of('Transaction Not Permitted to Cardholder'),
        BankDecline.notPermitted,
      );
      expect(BankDecline.of('Restricted Card'), BankDecline.restricted);
      expect(
        BankDecline.of('Exceeds Withdrawal Amount Limit'),
        BankDecline.overLimit,
      );
      expect(
        BankDecline.of('Issuer or Switch Inoperative'),
        BankDecline.bankUnavailable,
      );
      expect(BankDecline.of('Lost Card, Pick Up'), BankDecline.blocked);
      expect(
        BankDecline.of('3D Secure authentication failed'),
        BankDecline.authentication,
      );
      expect(BankDecline.of('Something new'), BankDecline.other);
      expect(BankDecline.of(''), BankDecline.other);
    });

    test('a card not activated for online purchases, in English or Arabic', () {
      for (final text in [
        'Card not activated for online purchases',
        'Card is not enabled for e-commerce',
        'Ecommerce transactions not allowed for this card',
        'Internet transactions are disabled',
        'البطاقة غير مفعلة للشراء عبر الإنترنت',
        'البطاقة غير مفعّلة للتجارة الإلكترونية',
      ]) {
        expect(
          BankDecline.of(text),
          BankDecline.notEnabledOnline,
          reason: text,
        );
      }
    });

    test('the form says what the bank said', () async {
      final moamalat = _RefusedWith('Do Not Honour');
      final model = CardPaymentModel(
        orders: fixtureDependencies(moamalat: moamalat).orders,
        moamalat: moamalat,
        order: order,
      );
      await model.start();
      await model.pay(_card);
      expect(model.problem, CardPaymentProblem.declined);
      expect(model.decline, BankDecline.notHonoured);
      // A new try starts with nothing said.
      moamalat.text = null;
      await model.pay(_card);
      expect(model.decline, isNull);
    });
  });

  group("the app's own card form", () {
    test("tells Moamalat's refusal with its step, code and text", () async {
      final moamalat = FakeMoamalatClient(decline: true);
      final refused = <(String, int, String)>[];
      final model = CardPaymentModel(
        orders: fixtureDependencies(moamalat: moamalat).orders,
        moamalat: moamalat,
        order: order,
        onRefused: (step, error) =>
            refused.add((step, error.message, error.detail)),
      );
      await model.start();
      await model.pay(_card);
      expect(model.problem, CardPaymentProblem.declined);
      expect(refused, [('charge', 12, 'Declined')]);
    });

    test('a lost connection is not a refusal', () async {
      final moamalat = _Unreachable();
      final refused = <String>[];
      final model = CardPaymentModel(
        orders: fixtureDependencies(moamalat: moamalat).orders,
        moamalat: moamalat,
        order: order,
        onRefused: (step, _) => refused.add(step),
      );
      await model.start();
      await model.pay(_card);
      expect(model.problem, CardPaymentProblem.network);
      expect(refused, isEmpty);
    });
  });
}
