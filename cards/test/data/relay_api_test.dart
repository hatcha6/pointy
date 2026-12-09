import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pointy_cards/src/data/api/relay_api.dart';
import 'package:pointy_cards/src/data/session/session_store.dart';

const _session = CustomerSession(
  sessionId: 's1',
  customerId: 'c1',
  phone: '218912345678',
  accessToken: 'pca1.old',
  refreshToken: 'pcr1.old',
);

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('every call says the app\'s language, Arabic until told', () async {
    final heard = <String?>[];
    final client = MockClient((request) async {
      heard.add(request.headers['Accept-Language']);
      return _json(200, {});
    });
    final api = RelayApi(
      baseUrl: Uri.parse('https://relay.test'),
      sessions: MemorySessionStore(null),
      client: client,
    );
    await api.get('/v1/cards/catalog');
    api.language = () => 'fr';
    await api.get('/v1/cards/catalog');
    expect(heard, ['ar', 'fr']);
  });

  test(
    'an expired access token is refreshed once and the calls repeated',
    () async {
      var refreshes = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/v1/customers/auth/refresh') {
          refreshes++;
          expect(jsonDecode(request.body)['refresh_token'], 'pcr1.old');
          return _json(200, {
            'access_token': 'pca1.new',
            'refresh_token': 'pcr1.new',
          });
        }
        if (request.headers['Authorization'] == 'Bearer pca1.new') {
          return _json(200, {
            'customer': {'id': 'c1'},
          });
        }
        return _json(401, {'code': 'token_expired'});
      });
      final sessions = MemorySessionStore(_session);
      final api = RelayApi(
        baseUrl: Uri.parse('https://relay.test'),
        sessions: sessions,
        client: client,
      );

      final answers = await Future.wait([
        api.get('/v1/customers/me', signedIn: true),
        api.get('/v1/customers/me', signedIn: true),
      ]);
      expect(
        answers.every((answer) => (answer['customer'] as Map)['id'] == 'c1'),
        isTrue,
      );
      expect(refreshes, 1);
      expect((await sessions.read())!.refreshToken, 'pcr1.new');
    },
  );

  test('a refused refresh signs the device out', () async {
    var signedOut = false;
    final client = MockClient((request) async {
      if (request.url.path == '/v1/customers/auth/refresh') {
        return _json(401, {'code': 'invalid_refresh'});
      }
      return _json(401, {'code': 'token_expired'});
    });
    final sessions = MemorySessionStore(_session);
    final api = RelayApi(
      baseUrl: Uri.parse('https://relay.test'),
      sessions: sessions,
      client: client,
    )..onSignedOut = () => signedOut = true;

    await expectLater(
      api.get('/v1/customers/me', signedIn: true),
      throwsA(
        isA<RelayApiException>().having((e) => e.code, 'code', 'token_expired'),
      ),
    );
    expect(signedOut, isTrue);
    expect(await sessions.read(), isNull);
  });

  test(
    'a refusal carries the relay code and body; a dead network says so',
    () async {
      final api = RelayApi(
        baseUrl: Uri.parse('https://relay.test/base'),
        sessions: MemorySessionStore(),
        client: MockClient((request) async {
          expect(request.url.path, '/base/v1/customers/auth/verify');
          return _json(400, {
            'code': 'wrong_code',
            'error': 'the code is wrong',
            'attempts_left': 3,
          });
        }),
      );
      await expectLater(
        api.post('/v1/customers/auth/verify', body: {}),
        throwsA(
          isA<RelayApiException>()
              .having((e) => e.code, 'code', 'wrong_code')
              .having((e) => e.body['attempts_left'], 'attempts_left', 3),
        ),
      );

      final offline = RelayApi(
        baseUrl: Uri.parse('https://relay.test'),
        sessions: MemorySessionStore(),
        client: MockClient((_) => throw http.ClientException('no route')),
      );
      await expectLater(
        offline.get('/v1/customers/catalog'),
        throwsA(
          isA<RelayApiException>().having(
            (e) => e.isNetwork,
            'isNetwork',
            isTrue,
          ),
        ),
      );
    },
  );

  test('a public route asks with the session when there is one', () async {
    final seen = <String?>[];
    final client = MockClient((request) async {
      if (request.url.path == '/v1/customers/auth/refresh') {
        return _json(401, {'code': 'invalid_refresh'});
      }
      final auth = request.headers['Authorization'];
      seen.add(auth);
      if (auth == 'Bearer pca1.old') {
        return _json(401, {'code': 'token_expired'});
      }
      return _json(200, {'available': false});
    });
    final sessions = MemorySessionStore(_session);
    final api = RelayApi(
      baseUrl: Uri.parse('https://relay.test'),
      sessions: sessions,
      client: client,
    );

    // A session that cannot be renewed is dropped, and the route answered as
    // anyone's, not failed.
    final answer = await api.get(
      '/v1/customers/esim/destinations',
      withSession: true,
    );
    expect(answer['available'], isFalse);
    expect(seen, ['Bearer pca1.old', null]);
    expect(await sessions.read(), isNull);

    // Signed out, it simply goes without.
    seen.clear();
    await api.get('/v1/customers/esim/destinations', withSession: true);
    expect(seen, [null]);
  });

  group('a slow line', () {
    // Bytes that arrive every [gap], [chunks] times.
    http.Client trickle(Duration gap, int chunks) =>
        MockClient.streaming((request, _) async {
          final body = utf8.encode(jsonEncode({'ok': 'x' * 64}));
          final size = (body.length / chunks).ceil();
          Stream<List<int>> parts() async* {
            for (var start = 0; start < body.length; start += size) {
              await Future<void>.delayed(gap);
              yield body.sublist(start, (start + size).clamp(0, body.length));
            }
          }

          return http.StreamedResponse(
            parts(),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

    RelayApi api(http.Client client) => RelayApi(
      baseUrl: Uri.parse('https://relay.test'),
      sessions: MemorySessionStore(),
      client: client,
      timeout: const Duration(milliseconds: 200),
      idleTimeout: const Duration(milliseconds: 150),
    );

    test('that keeps delivering is waited for past the timeout', () async {
      // ~400ms in all, longer than the 200ms timeout, never 150ms silent.
      final answer = await api(trickle(const Duration(milliseconds: 50), 8))
          .get('/v1/customers/catalog');
      expect(answer['ok'], 'x' * 64);
    });

    test('that stalls is a network error', () async {
      await expectLater(
        api(trickle(const Duration(milliseconds: 400), 2))
            .get('/v1/customers/catalog'),
        throwsA(
          isA<RelayApiException>().having((e) => e.isNetwork, 'network', true),
        ),
      );
    });
  });
}
