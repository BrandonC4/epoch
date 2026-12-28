import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps the session in the iOS Keychain or Android Keystore rather than plain preferences.
class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage();

  static const _key = 'epoch.session';
  static const _store = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;

  @override
  Future<String?> accessToken() async {
    try {
      return await _store.read(key: _key);
    } catch (_) {
      // An unreadable entry (restored backup, reset keystore) means signing in again, not crashing.
      return null;
    }
  }

  @override
  Future<void> removePersistedSession() => _store.delete(key: _key);

  @override
  Future<void> persistSession(String persistSessionString) => _store.write(key: _key, value: persistSessionString);
}
