import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../models/temp_mail.dart';

/// Why mail.tm refused, or that it could not be reached.
class MailTmException implements Exception {
  const MailTmException(this.status, [this.detail = '']);

  /// The HTTP status; 0 when no answer came at all.
  final int status;
  final String detail;

  /// Too many asks from this phone's address (mail.tm allows 40 a minute
  /// per IP, and a mobile network shares one address between many phones).
  bool get busy => status == 429;

  /// The token is no good: a new one is asked for with the password.
  bool get unauthorized => status == 401;

  /// The box is gone at mail.tm.
  bool get gone => status == 404;

  /// No answer at all, or one that stalled.
  bool get network => status == 0;

  @override
  String toString() =>
      'MailTmException($status${detail.isEmpty ? '' : ': $detail'})';
}

/// mail.tm's API, spoken to directly from the phone. Free, no key; its terms
/// ask for a visible link back (the box's page has it) and forbid a paid
/// wrapper or a proxy, so the relay never sits in between.
///
/// Every call is kept few: a box costs two calls to make, and the inbox is
/// read once per new mail, which mail.tm's live feed announces ([watch]).
class MailTmApi {
  MailTmApi({
    http.Client? client,
    Uri? baseUrl,
    Uri? hub,
    this.timeout = const Duration(seconds: 20),
    Random? random,
  }) : _client = client ?? http.Client(),
       baseUrl = baseUrl ?? Uri.parse('https://api.mail.tm'),
       hub = hub ?? Uri.parse('https://mercure.mail.tm/.well-known/mercure'),
       _random = random ?? Random.secure();

  final http.Client _client;
  final Uri baseUrl;

  /// mail.tm's live feed (Mercure, server-sent events).
  final Uri hub;
  final Duration timeout;
  final Random _random;

  /// Makes a box on mail.tm's public domain and signs in to it. A name
  /// already taken is simply drawn again.
  Future<MailBox> create({DateTime? now}) async {
    final domain = await _domain();
    for (var attempt = 0; ; attempt++) {
      final address = '${_name()}@$domain';
      final password = _password();
      try {
        final account = await _json(
          'POST',
          '/accounts',
          body: {'address': address, 'password': password},
        );
        final token = await _token(address, password);
        final made = now ?? DateTime.now();
        return MailBox(
          id: account['id'] as String,
          address: account['address'] as String? ?? address,
          password: password,
          token: token,
          createdAt: made,
          expiresAt: made.add(MailBox.lifetime),
        );
      } on MailTmException catch (e) {
        // 422: the name is taken (or refused); another is drawn.
        if (e.status != 422 || attempt >= 2) {
          rethrow;
        }
      }
    }
  }

  /// A fresh token for [box], from its password.
  Future<MailBox> signIn(MailBox box) async =>
      box.copyWith(token: await _token(box.address, box.password));

  /// The inbox, newest first (mail.tm's first page: 30 mails, more than a
  /// box lives long enough to get).
  Future<List<MailSummary>> messages(MailBox box) async {
    final json = await _json('GET', '/messages', token: box.token);
    final members = json['hydra:member'];
    return [
      if (members is List)
        for (final m in members)
          if (m is Map<String, dynamic>) MailSummary.fromJson(m),
    ]..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
  }

  /// One mail, whole.
  Future<MailMessage> message(MailBox box, MailSummary summary) async {
    final json = await _json(
      'GET',
      '/messages/${Uri.encodeComponent(summary.id)}',
      token: box.token,
    );
    return MailMessage.fromJson(summary, json);
  }

  /// Deletes the box and its mail at mail.tm. One already gone counts as
  /// deleted.
  Future<void> delete(MailBox box) async {
    try {
      await _json(
        'DELETE',
        '/accounts/${Uri.encodeComponent(box.id)}',
        token: box.token,
      );
    } on MailTmException catch (e) {
      if (!e.gone) {
        rethrow;
      }
    }
  }

  /// mail.tm's live feed for [box]: an event each time its account changes
  /// (a mail arrived). The stream ends, or errors, when the connection
  /// does; the caller reconnects. [idle] guards against a feed that went
  /// quiet without closing: the hub sends nothing between events, so it is
  /// generous, and simply ends the stream so a fresh one is opened.
  Stream<void> watch(
    MailBox box, {
    Duration idle = const Duration(minutes: 3),
  }) {
    late final StreamController<void> out;
    StreamSubscription<String>? lines;
    Timer? watchdog;
    var closed = false;

    void close() {
      if (closed) {
        return;
      }
      closed = true;
      watchdog?.cancel();
      unawaited(lines?.cancel());
      unawaited(out.close());
    }

    void arm() {
      watchdog?.cancel();
      // A timer of its own, not `Stream.timeout`: that never fires under the
      // widget tests' fake clock.
      watchdog = Timer(idle, close);
    }

    Future<void> open() async {
      final request =
          http.Request(
              'GET',
              hub.replace(queryParameters: {'topic': '/accounts/${box.id}'}),
            )
            ..headers.addAll({
              'Accept': 'text/event-stream',
              'Authorization': 'Bearer ${box.token}',
              'Cache-Control': 'no-cache',
            });
      try {
        final response = await _client.send(request).timeout(timeout);
        if (closed) {
          return;
        }
        if (response.statusCode != 200) {
          out.addError(MailTmException(response.statusCode));
          close();
          return;
        }
        arm();
        var data = false;
        lines = response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen(
              (line) {
                arm();
                if (line.startsWith('data:')) {
                  data = true;
                } else if (line.isEmpty && data) {
                  data = false;
                  out.add(null);
                }
              },
              onError: (Object e) {
                if (!closed) {
                  out.addError(const MailTmException(0, 'feed dropped'));
                }
                close();
              },
              onDone: close,
              cancelOnError: true,
            );
      } on Object {
        if (!closed) {
          out.addError(const MailTmException(0, 'feed unreachable'));
        }
        close();
      }
    }

    out = StreamController<void>(
      onListen: () => unawaited(open()),
      onCancel: close,
    );
    return out.stream;
  }

  /// mail.tm's own page, linked from the box as its terms ask.
  static final Uri site = Uri.parse('https://mail.tm');

  Future<String> _domain() async {
    final json = await _json('GET', '/domains');
    final members = json['hydra:member'];
    if (members is List) {
      for (final d in members) {
        if (d is Map &&
            d['isActive'] == true &&
            d['isPrivate'] != true &&
            d['domain'] is String) {
          return d['domain'] as String;
        }
      }
    }
    throw const MailTmException(503, 'no public domain');
  }

  Future<String> _token(String address, String password) async {
    final json = await _json(
      'POST',
      '/token',
      body: {'address': address, 'password': password},
    );
    final token = json['token'];
    if (token is! String || token.isEmpty) {
      throw const MailTmException(502, 'no token');
    }
    return token;
  }

  /// One call, read whole. A 429 is waited out once (mail.tm asks for a
  /// second), then reported.
  Future<Map<String, dynamic>> _json(
    String method,
    String path, {
    Map<String, Object>? body,
    String? token,
  }) async {
    for (var attempt = 0; ; attempt++) {
      final request = http.Request(method, baseUrl.resolve(path))
        ..headers.addAll({
          'Accept': 'application/json',
          if (body != null) 'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        });
      if (body != null) {
        request.body = jsonEncode(body);
      }
      final http.Response response;
      try {
        response = await http.Response.fromStream(
          await _client.send(request).timeout(timeout),
        ).timeout(timeout);
      } on Object catch (e) {
        throw MailTmException(0, e.runtimeType.toString());
      }
      final status = response.statusCode;
      if (status == 429 && attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        continue;
      }
      if (status < 200 || status >= 300) {
        throw MailTmException(status);
      }
      if (response.bodyBytes.isEmpty) {
        return const {};
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : const {};
    }
  }

  /// A name people can read back over the phone: a short word, a dot, and
  /// four letters and digits.
  String _name() {
    const words = [
      'noor',
      'sama',
      'rami',
      'hala',
      'zain',
      'layla',
      'omar',
      'yara',
      'adam',
      'maya',
      'sami',
      'lina',
      'karim',
      'dina',
      'nour',
      'reem',
    ];
    const tail = 'abcdefghjkmnpqrstuvwxyz23456789';
    final word = words[_random.nextInt(words.length)];
    final end = List.generate(4, (_) => tail[_random.nextInt(tail.length)]);
    return '$word.${end.join()}';
  }

  String _password() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
    return List.generate(
      24,
      (_) => chars[_random.nextInt(chars.length)],
    ).join();
  }
}
