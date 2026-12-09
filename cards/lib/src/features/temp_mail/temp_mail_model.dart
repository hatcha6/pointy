import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../../core/analytics/analytics.dart';
import '../../core/analytics/events.dart';
import '../../core/result.dart';
import '../../data/api/mail_tm_api.dart';
import '../../data/models/temp_mail.dart';
import '../../data/vault/temp_mail_vault.dart';

enum TempMailStage {
  /// Not on this build: the web app (mail.tm answers its own site only).
  unavailable,

  /// The keychain is being read.
  loading,

  /// No box: the welcome page.
  none,
  creating,
  live,

  /// Its hour is up, or the customer deleted it.
  ended,
}

/// What stopped a box being made, as the page words it.
enum TempMailProblem {
  /// mail.tm's limit for this network was reached: try in a minute.
  busy,

  /// No connection.
  network,

  /// Anything else.
  failed,
}

/// «بريد مؤقت»: one throwaway mailbox at a time, its inbox kept current
/// while the app is open.
///
/// New mail is announced by mail.tm's live feed; the inbox is read only
/// then, when the feed (re)connects, and when the app comes back to the
/// front, so a box spends a handful of calls an hour. The feed is closed
/// while the app is in the background (the phone would suspend it anyway),
/// and what arrived meanwhile is there the moment the app returns.
class TempMail extends ChangeNotifier {
  TempMail({
    required this.api,
    required this.vault,
    this.available = true,
    Analytics? analytics,
    DateTime Function()? clock,
    this.reconnectDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 15),
      Duration(seconds: 30),
      Duration(seconds: 60),
    ],
    this.followLifecycle = true,
  }) : analytics = analytics ?? NoAnalytics(),
       _clock = clock ?? DateTime.now,
       _stage = available ? TempMailStage.loading : TempMailStage.unavailable;

  final MailTmApi api;
  final TempMailVault vault;

  /// Whether this build can have a box at all.
  final bool available;
  final Analytics analytics;
  final DateTime Function() _clock;

  /// The time as the box counts it (its hour, the inbox's "minutes ago").
  DateTime now() => _clock();

  /// Waits between attempts to reopen the live feed; the last repeats.
  final List<Duration> reconnectDelays;

  /// Closes the feed in the background (off in tests).
  final bool followLifecycle;

  TempMailStage _stage;
  TempMailStage get stage => _stage;

  MailBox? _box;
  MailBox? get box => _stage == TempMailStage.live ? _box : null;

  List<MailSummary> _messages = const [];
  List<MailSummary> get messages => _messages;

  final Set<String> _read = {};
  bool isRead(MailSummary mail) => _read.contains(mail.id);
  int get unread => _messages.where((m) => !_read.contains(m.id)).length;

  TempMailProblem? _problem;

  /// Why the last attempt to make a box failed; cleared by the next.
  TempMailProblem? get problem => _problem;

  /// The inbox has been read at least once since the box was opened here.
  bool _checked = false;
  bool get checked => _checked;

  /// Mail that arrived while the app was open, for the shell to announce.
  final StreamController<MailSummary> _arrivals = StreamController.broadcast();
  Stream<MailSummary> get arrivals => _arrivals.stream;

  /// Whether the box's page is the one in front: then a new mail needs no
  /// banner, the page shows it.
  bool Function()? onScreen;

  final Map<String, MailMessage> _bodies = {};
  Future<void>? _restoring;
  StreamSubscription<void>? _feed;
  Timer? _reconnect;
  Timer? _expiry;
  Timer? _debounce;
  int _failures = 0;
  bool _foreground = true;
  AppLifecycleListener? _lifecycle;
  Future<void>? _reading;
  bool _readAgain = false;

  /// Reads the box kept on this phone, once. Pages call it as they show.
  Future<void> ensureLoaded() {
    if (!available) {
      return Future.value();
    }
    return _restoring ??= _restore();
  }

  Future<void> _restore() async {
    if (followLifecycle) {
      _lifecycle ??= AppLifecycleListener(onStateChange: _onLifecycle);
    }
    MailBox? box;
    try {
      final raw = await vault.read();
      if (raw != null && raw.isNotEmpty) {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        box = MailBox.fromJson(json['box'] as Map<String, dynamic>);
        _read.addAll([for (final id in json['read'] as List? ?? []) '$id']);
      }
    } on Object {
      box = null;
    }
    if (box == null) {
      _set(TempMailStage.none);
      return;
    }
    if (box.ended || box.expiredAt(_clock())) {
      // Its hour ran out while the app was closed.
      _box = box;
      _set(TempMailStage.ended);
      await _retire(box, reason: box.ended ? null : 'expired');
      return;
    }
    _box = box;
    _set(TempMailStage.live);
    _goLive();
  }

  /// Makes a new box, deleting the one there was.
  Future<void> create() async {
    if (!available || _stage == TempMailStage.creating) {
      return;
    }
    final old = _box;
    final started = _clock();
    _problem = null;
    _stop();
    _set(TempMailStage.creating);
    if (old != null && !old.ended) {
      unawaited(_retire(old, reason: 'replaced'));
    }
    try {
      final box = await api.create(now: _clock());
      _box = box;
      _messages = const [];
      _bodies.clear();
      _read.clear();
      _checked = true;
      await _save();
      analytics.tempMailCreated(took: _clock().difference(started));
      _set(TempMailStage.live);
      _goLive();
    } on MailTmException catch (e) {
      _problem = e.busy
          ? TempMailProblem.busy
          : e.network
          ? TempMailProblem.network
          : TempMailProblem.failed;
      analytics.tempMailCreateFailed('http_${e.status}');
      _set(TempMailStage.none);
    }
  }

  /// The customer deletes the box now.
  Future<void> delete() async {
    final box = _box;
    if (box == null || _stage != TempMailStage.live) {
      return;
    }
    _stop();
    _messages = const [];
    _bodies.clear();
    _set(TempMailStage.ended);
    await _retire(box, reason: 'deleted');
  }

  /// Reads the inbox now (pull to refresh, the app back in front).
  Future<void> refresh() async {
    if (_stage != TempMailStage.live) {
      return;
    }
    // One read at a time; asked again meanwhile, it reads once more after.
    if (_reading != null) {
      _readAgain = true;
      return _reading;
    }
    _reading = _readInbox();
    try {
      await _reading;
    } finally {
      _reading = null;
    }
    if (_readAgain) {
      _readAgain = false;
      await refresh();
    }
  }

  Future<void> _readInbox() async {
    final box = _box;
    if (box == null) {
      return;
    }
    try {
      final list = await _authorized((b) => api.messages(b));
      if (_box?.id != box.id || _stage != TempMailStage.live) {
        return;
      }
      final known = {for (final m in _messages) m.id};
      final fresh = _checked
          ? [
              for (final m in list)
                if (!known.contains(m.id)) m,
            ]
          : const <MailSummary>[];
      _messages = list;
      _checked = true;
      notifyListeners();
      for (final mail in fresh.reversed) {
        analytics.tempMailReceived(
          mail,
          after: mail.receivedAt.difference(box.createdAt),
        );
        _arrivals.add(mail);
      }
    } on MailTmException catch (e) {
      if (e.gone) {
        // Deleted at mail.tm: the box is over.
        _stop();
        _set(TempMailStage.ended);
        await _retire(box, reason: 'gone');
      }
      // A busy or unreachable mail.tm leaves the inbox as it was.
    }
  }

  /// One mail, whole; read once and kept while the box lives. Opening it
  /// marks it read.
  Future<Result<MailMessage>> open(MailSummary mail) async {
    markRead(mail);
    final kept = _bodies[mail.id];
    if (kept != null) {
      return Ok(kept);
    }
    return Result.guard(() async {
      final message = await _authorized((b) => api.message(b, mail));
      _bodies[mail.id] = message;
      return message;
    });
  }

  /// The body already read, if any: a page shows it at once.
  MailMessage? kept(MailSummary mail) => _bodies[mail.id];

  /// The inbox's mail with [id], if it is there.
  MailSummary? find(String id) =>
      _messages.where((m) => m.id == id).firstOrNull;

  void markRead(MailSummary mail) {
    if (_read.add(mail.id)) {
      notifyListeners();
      unawaited(_save());
    }
  }

  /// [call] with the box's token, signing in again once if mail.tm says the
  /// token is no longer good.
  Future<T> _authorized<T>(Future<T> Function(MailBox box) call) async {
    final box = _box!;
    try {
      return await call(box);
    } on MailTmException catch (e) {
      if (!e.unauthorized) {
        rethrow;
      }
      final renewed = await api.signIn(box);
      if (_box?.id == box.id) {
        _box = renewed;
        unawaited(_save());
      }
      return call(renewed);
    }
  }

  void _goLive() {
    final box = _box!;
    _expiry?.cancel();
    final left = box.expiresAt.difference(_clock());
    _expiry = Timer(left.isNegative ? Duration.zero : left, _expire);
    if (_foreground) {
      _listen();
    }
  }

  Future<void> _expire() async {
    final box = _box;
    if (box == null || _stage != TempMailStage.live) {
      return;
    }
    _stop();
    _set(TempMailStage.ended);
    await _retire(box, reason: 'expired');
  }

  /// Opens the live feed and reads the inbox: whatever came while it was
  /// closed is caught up on at each (re)connection.
  void _listen() {
    final box = _box;
    if (box == null || _stage != TempMailStage.live || _feed != null) {
      return;
    }
    _reconnect?.cancel();
    unawaited(refresh());
    _feed = api
        .watch(box)
        .listen(
          (_) {
            _failures = 0;
            // A mail can bring two events (received, then counted): one read.
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 400), refresh);
          },
          onError: (Object e) async {
            if (e is MailTmException && e.unauthorized && _box != null) {
              try {
                _box = await api.signIn(_box!);
                unawaited(_save());
              } on Object {
                // Tried again at the next connection.
              }
            }
          },
          onDone: _dropped,
        );
  }

  void _dropped() {
    _feed = null;
    if (_stage != TempMailStage.live || !_foreground) {
      return;
    }
    final wait =
        reconnectDelays[_failures.clamp(0, reconnectDelays.length - 1)];
    _failures++;
    _reconnect?.cancel();
    _reconnect = Timer(wait, _listen);
  }

  /// Closes the feed and every timer (the box itself stays).
  void _stop() {
    _expiry?.cancel();
    _closeFeed();
  }

  void _closeFeed() {
    _reconnect?.cancel();
    _debounce?.cancel();
    final feed = _feed;
    _feed = null;
    unawaited(feed?.cancel());
  }

  void _onLifecycle(AppLifecycleState state) {
    final front = state == AppLifecycleState.resumed;
    if (front == _foreground) {
      return;
    }
    _foreground = front;
    if (front) {
      if (_box case final box? when _stage == TempMailStage.live) {
        if (box.expiredAt(_clock())) {
          unawaited(_expire());
        } else {
          _failures = 0;
          _listen();
        }
      }
    } else {
      _closeFeed();
    }
  }

  /// Deletes [box] at mail.tm, keeping a note to try again until it is
  /// gone. [reason] is told to analytics (null when it already was).
  Future<void> _retire(MailBox box, {String? reason}) async {
    if (reason != null) {
      analytics.tempMailEnded(reason);
    }
    final current = _box?.id == box.id;
    if (current) {
      _box = box.copyWith(ended: true);
      await _save();
    }
    try {
      await _deleteAtMailTm(box);
      if (_box?.id == box.id) {
        // Gone at mail.tm: nothing of it stays on the phone.
        await vault.clear();
      }
    } on Object {
      // Kept as ended: deleted at the next launch.
    }
  }

  Future<void> _deleteAtMailTm(MailBox box) async {
    try {
      await api.delete(box);
    } on MailTmException catch (e) {
      if (!e.unauthorized) {
        rethrow;
      }
      await api.delete(await api.signIn(box));
    }
  }

  Future<void> _save() async {
    final box = _box;
    if (box == null) {
      return;
    }
    try {
      await vault.write(
        jsonEncode({'box': box.toJson(), 'read': _read.toList()}),
      );
    } on Object {
      // The box still works this session; it is simply not kept.
    }
  }

  void _set(TempMailStage stage) {
    _stage = stage;
    notifyListeners();
  }

  @override
  void dispose() {
    _stop();
    _lifecycle?.dispose();
    unawaited(_arrivals.close());
    super.dispose();
  }
}
