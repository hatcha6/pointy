import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/src/data/models/catalog.dart';
import 'package:pointy_cards/src/data/models/order.dart';
import 'package:pointy_cards/src/features/checkout/checkout_model.dart';
import 'package:pointy_cards/src/features/checkout/payment_memory.dart';
import 'package:pointy_cards/src/shared/phone_input_formatter.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// The fixture relay, with the order and confirm routes answered by [orders]
/// and [confirm]; everything else as the fixture has it.
({http.Client client, List<String> paths}) _relay({
  http.Response Function(Map<String, dynamic> body)? orders,
  http.Response Function()? confirm,
}) {
  final fixture = fixtureRelay();
  final paths = <String>[];
  final client = MockClient((request) async {
    final path = request.url.path;
    paths.add('${request.method} $path');
    if (orders != null &&
        request.method == 'POST' &&
        path == '/v1/customers/orders') {
      return orders(jsonDecode(request.body) as Map<String, dynamic>);
    }
    if (confirm != null &&
        request.method == 'POST' &&
        path.endsWith('/confirm')) {
      return confirm();
    }
    final copy = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = request.bodyBytes;
    return fixture.send(copy).then(http.Response.fromStream);
  });
  return (client: client, paths: paths);
}

CheckoutModel _checkout(http.Client client) {
  final brand = CardBrand.fromJson(
    (fixtureCatalog['brands'] as List).first as Map<String, dynamic>,
  );
  return CheckoutModel(
    orders: fixtureDependencies(client: client).orders,
    brand: brand,
    item: brand.items[1],
  )..useCredit = false;
}

void main() {
  test('a card the relay refuses as unavailable stops being offered, and the '
      'shelf is read again', () async {
    final relay = _relay(
      orders: (_) => _json({
        'code': 'item_unavailable',
        'message': 'this card cannot be bought right now',
      }, 409),
    );
    final model = _checkout(relay.client);
    await model.load();
    var staleShelf = 0;
    model.orders.shelfStale.addListener(() => staleShelf++);

    await model.pay();
    expect(model.unavailable, isTrue);
    expect(staleShelf, 1);
    expect(model.order, isNull);
  });

  test('a way to pay the gateway switched off leaves the choices', () async {
    final relay = _relay(
      orders: (_) => _json({
        'code': 'method_unavailable',
        'message': 'this payment method is not available right now',
      }, 422),
    );
    final model = _checkout(relay.client);
    await model.load();
    final sadad = model.options!.methods.firstWhere(
      (m) => m.key == 'dafa_sadad',
    );
    model.choose(sadad);

    await model.pay();
    expect(
      model.options!.methods.map((m) => m.key),
      isNot(contains('dafa_sadad')),
    );
    expect(model.method, isNotNull);
    expect(model.method!.key, isNot('dafa_sadad'));
    expect(model.unavailable, isFalse);

    // The next checkout reads the ways to pay again, not a kept copy.
    final reads = relay.paths
        .where((p) => p == 'GET /v1/customers/payment-methods')
        .length;
    await model.orders.checkoutOptions();
    expect(
      relay.paths.where((p) => p == 'GET /v1/customers/payment-methods'),
      hasLength(reads + 1),
    );
  });

  test('the ways to pay are read once for checkouts close together', () async {
    final relay = _relay();
    final orders = fixtureDependencies(client: relay.client).orders;
    await orders.checkoutOptions();
    await orders.checkoutOptions();
    expect(
      relay.paths.where((p) => p == 'GET /v1/customers/payment-methods'),
      hasLength(1),
    );
  });

  test('a wallet code refused because the card ran out ends the order, so '
      'the sheet hands it on instead of asking again', () async {
    final relay = _relay(
      orders: (body) => _json({
        'order': fixtureOrder(
          id: 'order-w',
          status: 'awaiting_payment',
          item: body['item'] as String,
          nextAction: 'otp',
          withCodes: false,
        ),
      }, 201),
      confirm: () => _json({
        'code': 'item_unavailable',
        'message': 'this card cannot be bought right now',
        'order': fixtureOrder(
          id: 'order-w',
          status: 'failed',
          withCodes: false,
          errorCode: 'item_unavailable',
        ),
      }, 409),
    );
    final model = _checkout(relay.client);
    await model.load();
    model.choose(
      model.options!.methods.firstWhere((m) => m.key == 'dafa_edfali'),
    );
    await model.pay(payer: const PayerDetails(payer: '0912345678'));
    expect(model.order?.status, OrderStatus.awaitingPayment);

    final order = await model.confirm('123456');
    expect(order?.status, OrderStatus.failed);
    expect(order?.errorCode, 'item_unavailable');
    expect(model.unavailable, isTrue);
  });

  group('phone field', () {
    final formatter = PhoneInputFormatter(allowed: RegExp(r'[0-9+ ٠-٩]'));
    TextEditingValue format(TextEditingValue value) =>
        formatter.formatEditUpdate(TextEditingValue.empty, value);

    test('what already fits is left exactly as the keyboard sent it', () {
      const typed = TextEditingValue(
        text: '0912',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 2, end: 4),
      );
      expect(format(typed), typed);
    });

    test('anything cut comes back with no range past its end', () {
      // A pasted sentence, longer than a number, mid-composition: the
      // keyboard's ranges were for the 29 characters it sent.
      const pasted = TextEditingValue(
        text: 'رقمي 0912345678 اتصل بي الآن',
        selection: TextSelection.collapsed(offset: 29),
        composing: TextRange(start: 0, end: 29),
      );
      final kept = format(pasted);
      expect(kept.text, ' 0912345678   ');
      expect(kept.selection, TextSelection.collapsed(offset: kept.text.length));
      expect(kept.composing, TextRange.empty);

      final long = format(
        const TextEditingValue(
          text: '+218 91 234 5678 99',
          selection: TextSelection.collapsed(offset: 19),
        ),
      );
      expect(long.text.length, 16);
      expect(long.selection.baseOffset, 16);
    });
  });
}
