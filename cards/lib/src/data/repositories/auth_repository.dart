import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/analytics/analytics.dart';
import '../../core/analytics/events.dart';
import '../../core/result.dart';
import '../api/relay_api.dart';
import '../models/customer.dart';
import '../session/session_store.dart';
import 'attribution_repository.dart';

/// Phone sign-in and the device's session.
///
/// [session] is what the app listens to: it turns null when the customer signs
/// out here, deletes the account, or the relay ends the session.
class AuthRepository {
  AuthRepository({
    required this.api,
    required this.sessions,
    this.preferences,
    this.attribution,
    Analytics? analytics,
  }) : analytics = analytics ?? NoAnalytics() {
    api.onSignedOut = () {
      session.value = null;
      onEnded?.call();
    };
  }

  /// Told when the relay ended the session under the app (signed out from
  /// another device, the account deleted elsewhere): what this phone holds of
  /// the customer goes, as on a sign-out here. Never for a session that only
  /// could not be read at launch, which is still the customer's.
  void Function()? onEnded;

  final RelayApi api;

  /// Told how each sign-in step went, and of a sign-out.
  final Analytics analytics;
  final SessionStore sessions;
  final SharedPreferencesAsync? preferences;

  /// Where the customer came from: it rides on the sign-in.
  final AttributionRepository? attribution;
  final ValueNotifier<CustomerSession?> session = ValueNotifier(null);

  /// Reads the saved session at launch.
  Future<void> restore() async {
    session.value = await sessions.read();
  }

  /// When the app comes back to the front with no session: the launch may
  /// have come before the phone's keychain could be read (iOS starts apps
  /// early and in the background), so it is asked again. A session that is
  /// there signs the customer back in without a code.
  Future<void> restoreIfMissing() async {
    if (session.value != null) {
      return;
    }
    final saved = await sessions.read();
    if (saved != null && session.value == null) {
      session.value = saved;
    }
  }

  bool get isSignedIn => session.value != null;

  Future<Result<CodeChallenge>> requestCode(String phone) async {
    final result = await Result.guard(() async {
      final answer = await api.post(
        '/v1/customers/auth/otp',
        body: {'phone': phone},
      );
      return CodeChallenge.fromJson(answer);
    });
    switch (result) {
      case Ok():
        analytics.signInCodeRequested();
      case Error(:final exception):
        analytics.signInFailed('phone', errorCodeOf(exception));
    }
    return result;
  }

  Future<Result<Customer>> verify(String phone, String code) async {
    final result = await _verify(phone, code);
    switch (result) {
      // After the session is set, so the event joins the customer.
      case Ok():
        analytics.signedIn();
      case Error(:final exception):
        analytics.signInFailed('code', errorCodeOf(exception));
    }
    return result;
  }

  Future<Result<Customer>> _verify(String phone, String code) =>
      Result.guard(() async {
        final answer = await api.post(
          '/v1/customers/auth/verify',
          // The relay signs this device in again with the code it just
          // accepted, for a short while: a lost answer is asked again.
          idempotent: true,
          body: {
            'phone': phone,
            'code': code,
            'device': {
              'id': await _deviceId(),
              'name': _deviceName(),
              'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
            },
            'attribution': ?attribution?.forSignIn,
          },
        );
        final signedIn = CustomerSession.fromSignIn(answer);
        await sessions.write(signedIn);
        session.value = signedIn;
        attribution?.signedIn(answer);
        return Customer.fromJson(
          answer['customer'] as Map<String, dynamic>? ?? const {},
        );
      });

  Future<Result<Customer>> me() => Result.guard(() async {
    final answer = await api.get('/v1/customers/me', signedIn: true);
    return Customer.fromJson(
      answer['customer'] as Map<String, dynamic>? ?? const {},
    );
  });

  Future<Result<List<DeviceSession>>> devices() => Result.guard(() async {
    final answer = await api.get('/v1/customers/me/sessions', signedIn: true);
    return [
      for (final row in (answer['sessions'] as List? ?? const []))
        if (row is Map<String, dynamic>) DeviceSession.fromJson(row),
    ];
  });

  Future<Result<void>> signOutOtherDevices() => Result.guard(() async {
    await api.delete('/v1/customers/me/sessions');
  });

  /// Tells the relay where this device takes notifications, so the
  /// company's console can reach this customer here; "" stops it.
  Future<Result<void>> registerPushToken(String token) =>
      Result.guard(() async {
        await api.put(
          '/v1/customers/me/push',
          body: {'token': token},
          signedIn: true,
        );
      });

  /// Signs this device out, at once: the session is forgotten here first,
  /// and the relay is told on the way out. The customer asked to be signed
  /// out, and a slow or missing connection must not keep them waiting.
  Future<void> signOut() async {
    // Before the session goes, so the event is still the customer's.
    analytics.signedOut();
    final leaving = await sessions.read();
    await _forget();
    if (leaving == null) {
      return;
    }
    unawaited(_endOnRelay(leaving));
  }

  /// Ends [leaving] on the relay too, so it leaves the customer's list of
  /// devices. Its access token may have run out: it is renewed once, by
  /// hand, since the stored session is already gone. Already ended, or
  /// offline: the relay's copy runs out on its own.
  Future<void> _endOnRelay(CustomerSession leaving) async {
    const logout = '/v1/customers/auth/logout';
    try {
      await api.post(logout, bearer: leaving.accessToken);
    } on RelayApiException catch (error) {
      if (error.code != 'token_expired') {
        return;
      }
      try {
        final renewed = await api.post(
          '/v1/customers/auth/refresh',
          body: {'refresh_token': leaving.refreshToken},
        );
        if (renewed['access_token'] case final String token) {
          await api.post(logout, bearer: token);
        }
      } on RelayApiException {
        // Nothing more to try.
      }
    }
  }

  /// Deletes the account (App Store guideline 5.1.1(v)). A deletion whose
  /// answer was lost may have gone through: asked again, an account the
  /// relay no longer knows (401/404) is the deletion done.
  Future<Result<void>> deleteAccount() => Result.guard(() async {
    try {
      await api.delete('/v1/customers/me', idempotent: true);
    } on RelayApiException catch (error) {
      final gone =
          _deletionSent && (error.status == 401 || error.status == 404);
      if (!gone) {
        if (error.isNetwork) {
          _deletionSent = true;
        }
        rethrow;
      }
    }
    _deletionSent = false;
    analytics.accountDeleted();
    await _forget();
  });

  /// A deletion went out and its answer never came back.
  bool _deletionSent = false;

  Future<void> _forget() async {
    await sessions.clear();
    session.value = null;
  }

  /// A random id kept for this install, so the device list can tell two
  /// phones of the same model apart.
  /// The same id for every sign-in of this install, held in memory too: a
  /// verify sent again after a lost answer must name the same device for
  /// the relay to take its code again, even where the id could not be
  /// stored.
  Future<String> _deviceId() => _device ??= _readDeviceId();
  Future<String>? _device;

  Future<String> _readDeviceId() async {
    const key = 'cards.device_id';
    String? stored;
    try {
      stored = await preferences?.getString(key);
    } on Exception {
      stored = null;
    }
    if (stored != null && stored.isNotEmpty) {
      return stored;
    }
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    try {
      await preferences?.setString(key, id);
    } on Exception {
      // Kept for this launch all the same.
    }
    return id;
  }

  /// The device as the list names it. A browser sends none: the account
  /// page names it in the customer's language from its platform.
  static String _deviceName() {
    if (kIsWeb) {
      return '';
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'iPhone',
      TargetPlatform.android => 'Android',
      _ => defaultTargetPlatform.name,
    };
  }
}
