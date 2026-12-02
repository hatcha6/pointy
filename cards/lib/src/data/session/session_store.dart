import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A signed-in device: the relay's token pair and who it is for.
class CustomerSession {
  const CustomerSession({
    required this.sessionId,
    required this.customerId,
    required this.phone,
    required this.accessToken,
    required this.refreshToken,
  });

  /// From the verify answer.
  factory CustomerSession.fromSignIn(Map<String, dynamic> json) {
    final customer = json['customer'] as Map<String, dynamic>? ?? const {};
    return CustomerSession(
      sessionId: json['session_id'] as String? ?? '',
      customerId: customer['id'] as String? ?? '',
      phone: customer['phone'] as String? ?? '',
      accessToken: json['access_token'] as String? ?? '',
      refreshToken: json['refresh_token'] as String? ?? '',
    );
  }

  factory CustomerSession.fromJson(Map<String, dynamic> json) =>
      CustomerSession(
        sessionId: json['session_id'] as String? ?? '',
        customerId: json['customer_id'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        accessToken: json['access_token'] as String? ?? '',
        refreshToken: json['refresh_token'] as String? ?? '',
      );

  final String sessionId;
  final String customerId;
  final String phone;
  final String accessToken;
  final String refreshToken;

  /// The same device with the pair a refresh answered.
  CustomerSession rotated(Map<String, dynamic> json) => CustomerSession(
    sessionId: sessionId,
    customerId: customerId,
    phone: phone,
    accessToken: json['access_token'] as String? ?? accessToken,
    refreshToken: json['refresh_token'] as String? ?? refreshToken,
  );

  Map<String, dynamic> toJson() => {
    'session_id': sessionId,
    'customer_id': customerId,
    'phone': phone,
    'access_token': accessToken,
    'refresh_token': refreshToken,
  };
}

/// Where the session lives between launches.
abstract class SessionStore {
  Future<CustomerSession?> read();
  Future<void> write(CustomerSession session);
  Future<void> clear();
}

/// The device's keychain / keystore: a refresh token is as good as the
/// customer's codes, so it never goes into plain preferences.
///
/// Kept across app updates on both platforms. On iOS it is readable from the
/// first unlock after a restart, not only while the phone is unlocked: iOS
/// starts apps ahead of time and in the background (prewarming, a push, after
/// an update), and a session that could not be read then left the app signed
/// out for the whole run. "This device only" keeps it out of backups and off
/// other phones; a restored phone signs in again.
class SecureSessionStore implements SessionStore {
  SecureSessionStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'cards.session.v1';
  static const _iOS = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
    synchronizable: false,
  );
  final FlutterSecureStorage _storage;
  CustomerSession? _cached;
  bool _loaded = false;
  bool _rewritten = false;

  @override
  Future<CustomerSession?> read() async {
    if (_loaded) {
      return _cached;
    }
    final String? raw;
    try {
      raw = await _storage.read(key: _key, iOptions: _iOS);
    } on Exception {
      // The keychain could not be asked (locked, still starting): not known
      // yet, so nothing is remembered and the next read asks again.
      return null;
    }
    try {
      _cached = raw == null
          ? null
          : CustomerSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      // Unreadable contents are a signed-out device, not a crash.
      _cached = null;
    }
    _loaded = true;
    final cached = _cached;
    if (cached != null && !_rewritten) {
      // Once a run: a session saved by an older build moves to the
      // accessibility above, without waiting for its next refresh.
      _rewritten = true;
      unawaited(_save(cached).catchError((Object _) {}));
    }
    return _cached;
  }

  @override
  Future<void> write(CustomerSession session) async {
    _cached = session;
    _loaded = true;
    _rewritten = true;
    await _save(session);
  }

  Future<void> _save(CustomerSession session) => _storage.write(
    key: _key,
    value: jsonEncode(session.toJson()),
    iOptions: _iOS,
  );

  @override
  Future<void> clear() async {
    _cached = null;
    _loaded = true;
    await _storage.delete(key: _key, iOptions: _iOS);
  }
}

/// In memory only: tests and the preview harness.
class MemorySessionStore implements SessionStore {
  MemorySessionStore([this._session]);

  CustomerSession? _session;

  /// The session as it stands, without waiting.
  CustomerSession? get current => _session;

  @override
  Future<CustomerSession?> read() async => _session;

  @override
  Future<void> write(CustomerSession session) async => _session = session;

  @override
  Future<void> clear() async => _session = null;
}
