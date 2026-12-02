import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pointy_cards/src/data/api/relay_api.dart';
import 'package:pointy_cards/src/data/repositories/auth_repository.dart';
import 'package:pointy_cards/src/data/session/session_store.dart';

const _session = CustomerSession(
  sessionId: 's1',
  customerId: 'c1',
  phone: '218912345678',
  accessToken: 'pca1.a',
  refreshToken: 'pcr1.r',
);

/// A keychain that is locked until told otherwise, and records how items
/// are written.
class _Keychain extends FlutterSecureStorage {
  _Keychain([this.saved]);

  String? saved;
  bool locked = false;
  final writes = <AppleOptions?>[];

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (locked) {
      throw PlatformException(
        code: '-25308',
        message: 'interaction not allowed',
      );
    }
    return saved;
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writes.add(iOptions);
    saved = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => saved = null;
}

void main() {
  test('a keychain that cannot be read yet is asked again, not '
      'remembered as signed out', () async {
    final keychain = _Keychain(jsonEncode(_session.toJson()))..locked = true;
    final store = SecureSessionStore(keychain);
    expect(await store.read(), isNull);
    keychain.locked = false;
    expect((await store.read())?.refreshToken, 'pcr1.r');
  });

  test('a session saved by an older build is written again, readable '
      'after the first unlock and on this device only', () async {
    final keychain = _Keychain(jsonEncode(_session.toJson()));
    final store = SecureSessionStore(keychain);
    expect((await store.read())?.sessionId, 's1');
    await store.read();
    await Future<void>.delayed(Duration.zero);
    expect(keychain.writes, hasLength(1));
    final options = keychain.writes.single!.toMap();
    expect(options['accessibility'], 'first_unlock_this_device');
    expect(options['synchronizable'], 'false');
  });

  test('a launch that could not read the session signs back in when the '
      'app comes forward', () async {
    final keychain = _Keychain(jsonEncode(_session.toJson()))..locked = true;
    final sessions = SecureSessionStore(keychain);
    final auth = AuthRepository(
      api: RelayApi(
        baseUrl: Uri.parse('https://relay.test'),
        sessions: sessions,
        client: MockClient((_) async => http.Response('{}', 200)),
      ),
      sessions: sessions,
    );
    await auth.restore();
    expect(auth.isSignedIn, isFalse);
    keychain.locked = false;
    await auth.restoreIfMissing();
    expect(auth.session.value?.customerId, 'c1');
  });
}
