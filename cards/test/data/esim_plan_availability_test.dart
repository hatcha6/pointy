import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/src/data/models/esim.dart';

void main() {
  test('a plan the relay says the balance cannot pay for is not on sale; '
      'an older relay that says nothing sells every plan', () {
    Map<String, dynamic> plan([Object? available]) => {
      'item': 'esim:ea.TN1G7',
      'price': '15.000',
      'available': ?available,
    };
    expect(EsimPlan.fromJson(plan(false)).available, isFalse);
    expect(EsimPlan.fromJson(plan(true)).available, isTrue);
    expect(EsimPlan.fromJson(plan()).available, isTrue);
  });

  test(
    'the shelf and «حسابي» asking for the credit at once read it once',
    () async {
      final fixture = fixtureRelay();
      var reads = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/v1/customers/credit') {
          reads++;
        }
        final copy = http.Request(request.method, request.url)
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes;
        return fixture.send(copy).then(http.Response.fromStream);
      });
      final orders = fixtureDependencies(client: client).orders;
      await Future.wait([orders.credit(), orders.credit()]);
      expect(reads, 1);
      await orders.credit();
      expect(reads, 2);
    },
  );
}
