import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../session/session_store.dart';

/// A refusal from the relay: its HTTP status, its machine `code` (e.g.
/// `wrong_code`, `price_changed`) and whatever else it said (`attempts_left`,
/// `retry_at`, the order…).
class RelayApiException implements Exception {
  const RelayApiException({
    required this.status,
    required this.code,
    this.message = '',
    this.body = const {},
  });

  final int status;
  final String code;
  final String message;
  final Map<String, dynamic> body;

  /// The relay could not be reached, or did not answer in time.
  bool get isNetwork => status == 0;

  @override
  String toString() => 'RelayApiException($status, $code: $message)';
}

/// The relay's customer API: JSON in, JSON out, the session's Bearer token on
/// every signed-in call. An expired access token is refreshed once, for every
/// caller waiting on it, and the call repeated.
class RelayApi {
  RelayApi({
    required this.baseUrl,
    required this.sessions,
    http.Client? client,
    this.timeout = const Duration(seconds: 25),
    this.idleTimeout = const Duration(seconds: 20),
    this.transferLimit = const Duration(minutes: 3),
    this.retryDelays = defaultRetryDelays,
  }) : _client = client ?? http.Client();

  final Uri baseUrl;
  final SessionStore sessions;
  final http.Client _client;

  /// The language the customer chose, sent as a bare `Accept-Language` tag
  /// on every call so what the relay writes (order names, pushes, the sign-in
  /// SMS) is in it. Arabic until the settings say otherwise.
  String Function() language = () => 'ar';

  /// How long the relay has to start answering (its status and headers).
  final Duration timeout;

  /// How long an answer may go without a single byte arriving. A slow line
  /// that keeps delivering is not cut off: on weak mobile data the shelf can
  /// take longer than [timeout] to arrive whole, and timing the whole
  /// download is what kept such customers on the loading screen until it
  /// gave up.
  final Duration idleTimeout;

  /// The longest an answer may take to arrive whole, however steadily.
  final Duration transferLimit;

  /// The waits before asking again, one per retry, when a request that is
  /// safe to repeat (a GET, or a POST that names its idempotency key) could
  /// not get through or found the relay busy (502/503/504). Mobile data
  /// drops a connection now and then: one dropped connection must not be
  /// an error page. Retried only while the first try started less than
  /// [timeout] ago, so a dead line still gives up in about [timeout].
  final List<Duration> retryDelays;

  static const defaultRetryDelays = [
    Duration(milliseconds: 700),
    Duration(milliseconds: 1800),
  ];
  Future<bool?>? _refreshing;

  /// Called when the session ended under the app (refresh refused): the app
  /// goes back to signed-out.
  void Function()? onSignedOut;

  /// The relay's own path, without a closing slash.
  late final String _root = baseUrl.path.replaceAll(RegExp(r'/$'), '');

  Uri resolve(String path, [Map<String, String>? query]) {
    return baseUrl.replace(path: '$_root$path', queryParameters: query);
  }

  /// [withSession] sends the session when there is one, for a public route
  /// whose answer can depend on who asks; signed out, it goes without.
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? query,
    bool signedIn = false,
    bool withSession = false,
    Map<String, String>? headers,
  }) => _send(
    'GET',
    path,
    query: query,
    signedIn: signedIn,
    withSession: withSession,
    headers: headers,
  );

  /// A GET that names the copy already held: null when the relay says that
  /// copy still stands (a 304, and nothing downloaded), else the new answer
  /// with the tag to name it by next time.
  Future<({Map<String, dynamic> body, String? etag})?> getIfChanged(
    String path, {
    String? etag,
    Map<String, String>? query,
    bool signedIn = false,
    bool withSession = false,
  }) async {
    final answered = <String, String>{};
    try {
      final body = await _send(
        'GET',
        path,
        query: query,
        signedIn: signedIn,
        withSession: withSession,
        headers: {'If-None-Match': ?etag},
        answered: answered,
      );
      return (body: body, etag: answered['etag']);
    } on RelayApiException catch (error) {
      if (error.status == 304 && etag != null) {
        return null;
      }
      rethrow;
    }
  }

  /// [bearer] sends that access token as it is, whatever session is stored
  /// (or none): the sign-out that follows a session already forgotten here.
  /// [idempotent]: the relay answers a repeat of this POST with the first
  /// one's outcome (an order's idempotency key), so a connection that
  /// dropped is asked again like a GET.
  Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    bool signedIn = false,
    bool withSession = false,
    String? bearer,
    bool idempotent = false,
  }) => _send(
    'POST',
    path,
    body: body ?? const {},
    signedIn: signedIn,
    withSession: withSession,
    headers: bearer == null ? null : {'Authorization': 'Bearer $bearer'},
    idempotent: idempotent,
  );

  Future<Map<String, dynamic>> put(
    String path, {
    Object? body,
    bool signedIn = false,
  }) => _send('PUT', path, body: body ?? const {}, signedIn: signedIn);

  /// [idempotent]: deleting it twice ends as deleting it once.
  Future<Map<String, dynamic>> delete(
    String path, {
    bool signedIn = true,
    bool idempotent = false,
  }) => _send('DELETE', path, signedIn: signedIn, idempotent: idempotent);

  /// A raw GET for callers that read headers (the catalog's ETag).
  Future<http.Response> getRaw(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
    bool withSession = false,
  }) async {
    http.Request build({required bool signed, String token = ''}) {
      final request = http.Request('GET', resolve(path, query));
      request.headers['Accept-Language'] = language();
      if (headers != null) {
        request.headers.addAll(headers);
      }
      if (signed && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      return request;
    }

    // [withSession]: the access token as it is, if there is one. Never
    // refreshed for this, and never what decides the answer: a token the
    // relay will not take is asked again unsigned.
    final token = withSession ? (await sessions.read())?.accessToken ?? '' : '';
    final answer = await _exchange(
      () => build(signed: withSession, token: token),
      retry: true,
    );
    if (answer.statusCode == 401 && token.isNotEmpty) {
      return _exchange(() => build(signed: false), retry: true);
    }
    return answer;
  }

  /// Sends the request [build] makes and reads its answer whole. With
  /// [retry], a connection that failed or a relay that answered busy is
  /// asked again after [retryDelays] (see there). A network failure is a
  /// [RelayApiException] with status 0.
  Future<http.Response> _exchange(
    http.BaseRequest Function() build, {
    required bool retry,
  }) async {
    final started = Stopwatch()..start();
    for (var attempt = 0; ; attempt++) {
      final again =
          retry && attempt < retryDelays.length && started.elapsed < timeout;
      try {
        final response = await _read(
          await _client.send(build()).timeout(timeout),
        );
        if (again && _busy.contains(response.statusCode)) {
          await Future<void>.delayed(retryDelays[attempt]);
          continue;
        }
        return response;
      } on Exception {
        if (!again || started.elapsed >= timeout) {
          throw const RelayApiException(status: 0, code: 'network');
        }
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
  }

  /// Answers of a relay (or the proxy before it) busy for a moment: a
  /// deploy, a restart. Asked again where the request is safe to repeat.
  static const _busy = {502, 503, 504};

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool signedIn = false,
    bool withSession = false,
    Map<String, String>? headers,
    Map<String, String>? answered,
    bool retried = false,
    bool idempotent = false,
  }) async {
    final encoded = body == null ? null : jsonEncode(body);
    final sent = <String, String>{
      'Accept': 'application/json',
      'Accept-Language': language(),
      ...?headers,
    };
    if (encoded != null) {
      sent['Content-Type'] = 'application/json';
    }
    var sentSession = false;
    if (signedIn || withSession) {
      final session = await sessions.read();
      if (session == null) {
        if (signedIn) {
          throw const RelayApiException(status: 401, code: 'unauthorized');
        }
      } else {
        sent['Authorization'] = 'Bearer ${session.accessToken}';
        sentSession = true;
      }
    }
    final response = await _exchange(() {
      final request = http.Request(method, resolve(path, query))
        ..headers.addAll(sent);
      if (encoded != null) {
        request.body = encoded;
      }
      return request;
    }, retry: method == 'GET' || idempotent);
    final decoded = _decode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      answered?.addAll(response.headers);
      return decoded;
    }
    final code = decoded['code'] as String? ?? 'http_${response.statusCode}';
    if (sentSession &&
        !retried &&
        response.statusCode == 401 &&
        code == 'token_expired') {
      // A public route asked once more without a session that could not be
      // renewed: it was signed out, and is answered as anyone.
      final renewed = await _refresh();
      if (renewed == null) {
        // The relay could not be reached to renew the session: that is a
        // connection problem to try again, not a customer to sign in again.
        throw const RelayApiException(status: 0, code: 'network');
      }
      if (renewed || (withSession && !signedIn)) {
        return _send(
          method,
          path,
          query: query,
          body: body,
          signedIn: signedIn,
          withSession: withSession,
          headers: headers,
          answered: answered,
          retried: true,
          idempotent: idempotent,
        );
      }
    }
    throw RelayApiException(
      status: response.statusCode,
      code: code,
      message: decoded['error'] as String? ?? '',
      body: decoded,
    );
  }

  /// The whole body of [streamed], given up on only when it stalls for
  /// [idleTimeout] or runs past [transferLimit].
  ///
  /// A watchdog timer of its own, not `Stream.timeout`: that one never
  /// delivers under the tests' fake clock, which left every widget test
  /// waiting on the shelf for ever.
  Future<http.Response> _read(http.StreamedResponse streamed) async {
    final bytes = BytesBuilder(copy: false);
    final done = Completer<void>();
    late final StreamSubscription<List<int>> subscription;
    Timer? idle;
    void fail() {
      if (!done.isCompleted) {
        done.completeError(TimeoutException('the answer stalled'));
      }
      unawaited(subscription.cancel());
    }

    void watch() {
      idle?.cancel();
      idle = Timer(idleTimeout, fail);
    }

    subscription = streamed.stream.listen(
      (chunk) {
        bytes.add(chunk);
        watch();
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) {
          done.completeError(error, stack);
        }
      },
      onDone: () {
        if (!done.isCompleted) {
          done.complete();
        }
      },
      cancelOnError: true,
    );
    watch();
    try {
      await done.future.timeout(transferLimit);
    } on TimeoutException {
      unawaited(subscription.cancel());
      rethrow;
    } finally {
      idle?.cancel();
    }
    return http.Response.bytes(
      bytes.takeBytes(),
      streamed.statusCode,
      request: streamed.request,
      headers: streamed.headers,
      isRedirect: streamed.isRedirect,
      persistentConnection: streamed.persistentConnection,
      reasonPhrase: streamed.reasonPhrase,
    );
  }

  /// One refresh at a time: every call that hit an expired token waits on the
  /// same one. True when renewed, false when the session is over, null when
  /// the relay could not be asked.
  Future<bool?> _refresh() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool?> _doRefresh() async {
    final session = await sessions.read();
    if (session == null) {
      return false;
    }
    try {
      final answer = await post(
        '/v1/customers/auth/refresh',
        body: {'refresh_token': session.refreshToken},
      );
      await sessions.write(session.rotated(answer));
      return true;
    } on RelayApiException catch (error) {
      if (error.status == 401) {
        await sessions.clear();
        onSignedOut?.call();
        return false;
      }
      // Unreachable, or busy (a 5xx): the session may well still be good.
      return error.isNetwork || error.status >= 500 || error.status == 429
          ? null
          : false;
    }
  }

  static Map<String, dynamic> _decode(String raw) {
    if (raw.trim().isEmpty) {
      return const {};
    }
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }
}
