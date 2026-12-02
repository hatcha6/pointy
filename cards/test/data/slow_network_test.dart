import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/src/core/result.dart';
import 'package:pointy_cards/src/data/api/relay_api.dart';
import 'package:pointy_cards/src/data/models/catalog.dart';
import 'package:pointy_cards/src/data/models/order.dart';
import 'package:pointy_cards/src/data/session/session_store.dart';
import 'package:pointy_cards/src/features/card_payment/page_load_watchdog.dart';
import 'package:pointy_cards/src/features/checkout/checkout_model.dart';
import 'package:pointy_cards/src/shared/art_file_service.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

const _quick = [Duration(milliseconds: 1), Duration(milliseconds: 1)];

RelayApi _api(
  http.Client client, {
  Duration timeout = const Duration(seconds: 25),
}) => RelayApi(
  baseUrl: Uri.parse('https://relay.test'),
  sessions: MemorySessionStore(),
  client: client,
  timeout: timeout,
  retryDelays: _quick,
);

/// A client whose first [drops] requests lose their connection.
({http.Client client, List<http.Request> sent}) _dropping(
  int drops, [
  http.Response Function(http.Request)? answer,
]) {
  final sent = <http.Request>[];
  return (
    client: MockClient((request) async {
      sent.add(request);
      if (sent.length <= drops) {
        throw http.ClientException('Connection reset by peer');
      }
      return answer?.call(request) ?? _json({'ok': true});
    }),
    sent: sent,
  );
}

void main() {
  group('a dropped connection', () {
    test('is asked again for a GET, and answers', () async {
      final relay = _dropping(2);
      expect((await _api(relay.client).get('/v1/x'))['ok'], isTrue);
      expect(relay.sent, hasLength(3));
    });

    test('is asked again for the shelf (getRaw)', () async {
      final relay = _dropping(1);
      final response = await _api(relay.client).getRaw('/v1/x');
      expect(response.statusCode, 200);
      expect(relay.sent, hasLength(2));
    });

    test('is a network error once the retries are spent', () async {
      final relay = _dropping(99);
      await expectLater(
        _api(relay.client).get('/v1/x'),
        throwsA(isA<RelayApiException>().having((e) => e.isNetwork, '', true)),
      );
      expect(relay.sent, hasLength(3));
    });

    test('is never asked again for a POST that could act twice', () async {
      final relay = _dropping(1);
      await expectLater(
        _api(relay.client).post('/v1/customers/orders/o1/confirm'),
        throwsA(isA<RelayApiException>()),
      );
      expect(relay.sent, hasLength(1));
    });

    test('is asked again, body and all, for an idempotent POST', () async {
      final relay = _dropping(1);
      await _api(relay.client)
          .post('/v1/customers/orders', body: {'k': 'v'}, idempotent: true);
      expect(relay.sent, hasLength(2));
      expect(jsonDecode(relay.sent.last.body), {'k': 'v'});
      expect(relay.sent.last.headers['Content-Type'], contains('json'));
    });

    test('that failed only after the timeout is not asked again', () async {
      final sent = <http.Request>[];
      final client = MockClient((request) async {
        sent.add(request);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        throw http.ClientException('gone');
      });
      await expectLater(
        _api(client, timeout: const Duration(milliseconds: 50)).get('/v1/x'),
        throwsA(isA<RelayApiException>()),
      );
      expect(sent, hasLength(1));
    });
  });

  test('a relay busy for a moment (503) is asked again for a GET', () async {
    var asked = 0;
    final client = MockClient((request) async {
      return ++asked == 1 ? _json({'code': 'busy'}, 503) : _json({'ok': 1});
    });
    expect((await _api(client).get('/v1/x'))['ok'], 1);
    expect(asked, 2);
  });

  group('an order whose answer was lost', () {
    CheckoutModel checkout(http.Client client) {
      final brand = CardBrand.fromJson(
        (fixtureCatalog['brands'] as List).first as Map<String, dynamic>,
      );
      return CheckoutModel(
        orders: fixtureDependencies(
          client: client,
          retryDelays: const [],
        ).orders,
        brand: brand,
        item: brand.items[1],
      );
    }

    ({http.Client client, List<Map<String, dynamic>> orders}) lossyRelay({
      required int lose,
      bool refuseChangedKey = false,
    }) {
      final fixture = fixtureRelay();
      final sent = <Map<String, dynamic>>[];
      final firstOfKey = <String, Map<String, dynamic>>{};
      final client = MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path == '/v1/customers/orders') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          sent.add(body);
          final key = body['idempotency_key'] as String;
          final first = firstOfKey.putIfAbsent(key, () => body);
          if (refuseChangedKey && first['quantity'] != body['quantity']) {
            return _json({'code': 'idempotency_key_reused'}, 409);
          }
          if (sent.length <= lose) {
            // Placed on the relay, but the answer never arrived.
            throw http.ClientException('Connection closed');
          }
          return _json({
            'order': fixtureOrder(
              id: 'order-$key',
              status: 'awaiting_payment',
              item: body['item'] as String,
              nextAction: 'hosted_page',
              method: 'dafa_moamalat',
            ),
          }, 201);
        }
        final copy = http.Request(request.method, request.url)
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes;
        return fixture.send(copy).then(http.Response.fromStream);
      });
      return (client: client, orders: sent);
    }

    test('is asked again with the same key, never a second order', () async {
      final relay = lossyRelay(lose: 1);
      final model = checkout(relay.client);
      await model.load();
      model.setUseCredit(false);

      expect(await model.pay(), isNull);
      expect(model.error, isA<RelayApiException>());

      final order = await model.pay();
      expect(order, isNotNull);
      expect(relay.orders, hasLength(2));
      expect(
        relay.orders.map((o) => o['idempotency_key']).toSet(),
        hasLength(1),
      );
    });

    test('and changed since, is placed under a new key at once', () async {
      final relay = lossyRelay(lose: 1, refuseChangedKey: true);
      final model = checkout(relay.client);
      await model.load();
      model.setUseCredit(false);

      expect(await model.pay(), isNull);
      model.setQuantity(2);
      final order = await model.pay();

      expect(order, isNotNull);
      expect(model.error, isNull);
      expect(relay.orders, hasLength(3));
      expect(
        relay.orders[2]['idempotency_key'],
        isNot(relay.orders[0]['idempotency_key']),
      );
      expect(relay.orders[2]['quantity'], 2);
    });
  });

  test('offers that could not be read say so, and read again', () async {
    var online = false;
    final client = MockClient((request) async {
      if (!online) {
        throw http.ClientException('off');
      }
      return _json({'offers': <Object>[]});
    });
    final offers = fixtureDependencies(
      client: client,
      retryDelays: const [],
    ).offers;
    await offers.refresh();
    expect(offers.loaded, isTrue);
    expect(offers.failed, isTrue);

    online = true;
    await offers.refresh();
    expect(offers.failed, isFalse);
  });

  group('an art download', () {
    http.Client trickle(Duration every, int chunks) =>
        MockClient.streaming((request, _) async {
          Stream<List<int>> parts() async* {
            for (var i = 0; i < chunks; i++) {
              await Future<void>.delayed(every);
              yield [i];
            }
          }

          return http.StreamedResponse(parts(), 200);
        });

    ArtFileService service(http.Client client) => ArtFileService(
      httpClient: client,
      idleTimeout: const Duration(milliseconds: 100),
    );

    test('that keeps arriving is read whole', () async {
      final answer = await service(trickle(const Duration(milliseconds: 30), 6))
          .get('https://relay.test/v1/customers/images/a');
      final bytes = await answer.content.expand((chunk) => chunk).toList();
      expect(bytes, [0, 1, 2, 3, 4, 5]);
    });

    test('that stalls fails, so it frees its place in the queue', () async {
      final answer = await service(
        trickle(const Duration(milliseconds: 300), 2),
      ).get('https://relay.test/v1/customers/images/a');
      await expectLater(
        answer.content.toList(),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('runs fewer at once than the default ten', () {
      expect(ArtFileService().concurrentFetches, lessThan(10));
    });
  });

  test('a deletion whose answer was lost is done once the relay no longer '
      'knows the account', () async {
    var asked = 0;
    final relay = fixtureRelay();
    final client = MockClient((request) async {
      if (request.method == 'DELETE' &&
          request.url.path == '/v1/customers/me') {
        if (++asked == 1) {
          throw http.ClientException('Connection closed');
        }
        return _json({'code': 'unauthorized'}, 401);
      }
      final copy = http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..bodyBytes = request.bodyBytes;
      return relay.send(copy).then(http.Response.fromStream);
    });
    final auth = fixtureDependencies(
      client: client,
      retryDelays: const [],
    ).auth;

    expect(await auth.deleteAccount(), isA<Error<void>>());
    expect(auth.isSignedIn, isTrue);
    expect(await auth.deleteAccount(), isA<Ok<void>>());
    expect(auth.isSignedIn, isFalse);
  });

  test('a 401 on a first deletion is never taken for one done', () async {
    final client = MockClient(
      (request) async => _json({'code': 'unauthorized'}, 401),
    );
    final auth = fixtureDependencies(
      client: client,
      retryDelays: const [],
    ).auth;
    expect(await auth.deleteAccount(), isA<Error<void>>());
  });

  test('a session the relay ended clears what the phone holds', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/v1/customers/auth/refresh') {
        return _json({'code': 'invalid_refresh'}, 401);
      }
      return _json({'code': 'token_expired'}, 401);
    });
    final dependencies = fixtureDependencies(
      client: client,
      retryDelays: const [],
    );
    await dependencies.vault.keep('order-1', const [
      CardCode(code: '1234', serial: 's', expiry: ''),
    ]);
    await dependencies.auth.me();
    await pumpEventQueue();

    expect(dependencies.auth.isSignedIn, isFalse);
    expect(await dependencies.vault.codes('order-1'), isNull);
  });

  test('a gateway page that never finishes loading is given up once', () {
    var stalled = 0;
    final watchdog = PageLoadWatchdog(
      onStalled: () => stalled++,
      limit: const Duration(milliseconds: 20),
    );
    return Future(() async {
      watchdog.started();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(stalled, 1);

      // A page that finishes in time is left alone.
      watchdog
        ..started()
        ..finished();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(stalled, 1);
      watchdog.dispose();
    });
  });

  test('Result still reaches the screen as an error', () async {
    final relay = _dropping(99);
    final result = await Result.guard(() => _api(relay.client).get('/v1/x'));
    expect(result, isA<Error<Map<String, dynamic>>>());
  });
}
