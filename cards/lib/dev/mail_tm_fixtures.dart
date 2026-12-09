// A stand-in for mail.tm (dev only, never shipped): its REST calls and its
// live feed, in memory, for the preview harness and the widget tests. A test
// or a preview drops mail in with [FakeMailTm.deliver] and the box hears it
// over the feed exactly as it would from mail.tm.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../src/data/api/mail_tm_api.dart';
import '../src/data/vault/temp_mail_vault.dart';
import '../src/features/temp_mail/temp_mail_model.dart';

class FakeMailTm {
  FakeMailTm({this.domain = 'dcpa.net', this.createStatus = 201});

  final String domain;

  /// What making an account answers: 201, or a refusal to test (429).
  int createStatus;

  /// The mail in the box, oldest first.
  final List<Map<String, Object>> mail = [];

  /// Every call made, as `METHOD /path`.
  final List<String> calls = [];

  final List<StreamController<List<int>>> _feeds = [];
  int _next = 0;
  String? _account;

  late final http.Client client = MockClient.streaming((request, body) async {
    final path = request.url.path;
    calls.add('${request.method} $path');
    if (request.url.host.startsWith('mercure')) {
      final feed = StreamController<List<int>>();
      _feeds.add(feed);
      feed.onCancel = () => _feeds.remove(feed);
      return http.StreamedResponse(feed.stream, 200);
    }
    final sent = await body.bytesToString();
    http.StreamedResponse answer(int status, [Object? json]) =>
        http.StreamedResponse(
          Stream.value(json == null ? const [] : utf8.encode(jsonEncode(json))),
          status,
        );
    switch ((request.method, path)) {
      case ('GET', '/domains'):
        return answer(200, {
          'hydra:member': [
            {'domain': domain, 'isActive': true, 'isPrivate': false},
          ],
        });
      case ('POST', '/accounts'):
        if (createStatus != 201) {
          return answer(createStatus);
        }
        final address = (jsonDecode(sent) as Map)['address'] as String;
        _account = 'acc-${_next++}';
        mail.clear();
        return answer(201, {'id': _account, 'address': address});
      case ('POST', '/token'):
        return answer(200, {'id': _account, 'token': 'tok-$_account'});
      case ('GET', '/messages'):
        return answer(200, {
          'hydra:member': [for (final m in mail.reversed) _summary(m)],
        });
      case ('DELETE', _) when path.startsWith('/accounts/'):
        mail.clear();
        return answer(204);
    }
    if (request.method == 'GET' && path.startsWith('/messages/')) {
      final id = path.substring('/messages/'.length);
      final found = mail.where((m) => m['id'] == id).firstOrNull;
      return found == null ? answer(404) : answer(200, found);
    }
    return answer(404);
  });

  /// A mail arrives: kept in the box, and announced on every open feed.
  void deliver({
    required String fromName,
    required String fromAddress,
    required String subject,
    String text = '',
    List<String> html = const [],
    DateTime? at,
  }) {
    final id = 'm${_next++}';
    final intro = text.isNotEmpty ? text : subject;
    mail.add({
      'id': id,
      'from': {'name': fromName, 'address': fromAddress},
      'subject': subject,
      'intro': intro.length > 120 ? intro.substring(0, 120) : intro,
      'text': text,
      'html': html,
      'hasAttachments': false,
      'createdAt': (at ?? DateTime.now()).toUtc().toIso8601String(),
    });
    final event = utf8.encode('id: $id\ndata: {"used": ${mail.length}}\n\n');
    for (final feed in [..._feeds]) {
      feed.add(event);
    }
  }

  /// Every open live feed ends, as a dropped connection would.
  void dropFeeds() {
    for (final feed in [..._feeds]) {
      feed.close();
    }
    _feeds.clear();
  }

  Map<String, Object> _summary(Map<String, Object> m) => {
    for (final key in ['id', 'from', 'subject', 'intro', 'hasAttachments'])
      key: m[key]!,
    'createdAt': m['createdAt']!,
  };

  /// A box on this fake: available, kept in memory, never asleep.
  TempMail box({DateTime Function()? clock}) => TempMail(
    api: MailTmApi(
      client: client,
      baseUrl: Uri.parse('https://api.mail.tm'),
      random: Random(7),
    ),
    vault: MemoryTempMailVault(),
    clock: clock,
    followLifecycle: false,
  );

  /// The mail the preview and the tests read.
  void deliverInstagram({DateTime? at}) => deliver(
    fromName: 'Instagram',
    fromAddress: 'security@mail.instagram.com',
    subject: '482913 هو رمز تأكيد Instagram',
    text:
        'مرحباً،\n\nأدخل هذا الرمز لتأكيد بريدك الإلكتروني: 482913\n\n'
        'إذا لم تطلب هذا الرمز، يمكنك تجاهل هذه الرسالة.',
    at: at,
  );

  void deliverDiscord({DateTime? at}) => deliver(
    fromName: 'Discord',
    fromAddress: 'noreply@discord.com',
    subject: 'Verify Email Address for Discord',
    html: [
      '<html><head><style>p{color:red}</style></head><body>'
          '<p>Hey noor,</p><p>Thanks for registering for an account on '
          'Discord! Before we get started, we just need to confirm that '
          'this is you.</p>'
          '<a href="https://click.discord.com/ls/click?upn=verify-abc">'
          'Verify Email</a>'
          '<p><a href="https://discord.com/privacy">Privacy</a> · '
          '<a href="https://discord.com/unsubscribe">Unsubscribe</a></p>'
          '</body></html>',
    ],
    at: at,
  );

  void deliverCanva({DateTime? at}) => deliver(
    fromName: 'Canva',
    fromAddress: 'start@engage.canva.com',
    subject: 'Your Canva login code',
    text: 'Use the code 7351 to log in. It expires in 10 minutes.',
    at: at,
  );
}
