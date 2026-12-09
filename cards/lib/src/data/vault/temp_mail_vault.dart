import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The throwaway mailbox, kept in the keychain: its password reads every
/// mail sent to it, so it is kept like a card's code. One box at a time.
abstract class TempMailVault {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

class SecureTempMailVault implements TempMailVault {
  SecureTempMailVault([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _key = 'cards.temp_mail.v1';

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  /// This vault's own key only: the keychain also holds the sign-in.
  @override
  Future<void> clear() => _storage.delete(key: _key);
}

class MemoryTempMailVault implements TempMailVault {
  String? _value;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String value) async => _value = value;

  @override
  Future<void> clear() async => _value = null;
}
