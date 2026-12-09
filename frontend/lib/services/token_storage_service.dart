import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Penyimpanan terenkripsi untuk Bearer token autentikasi menggunakan
/// Android Keystore / EncryptedSharedPreferences (serta Keychain/SecretService di Desktop).
/// Otomatis memigrasikan token lama dari SharedPreferences agar user tidak ter-logout.
class TokenStorageService {
  TokenStorageService._();

  static const String _secureKey = 'phonebook_auth_token_v1';
  static const String _legacyPrefsKey = 'token';

  static bool get _useSecureStorage =>
      !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static Future<String> getToken() async {
    if (_useSecureStorage) {
      try {
        final secureToken = (await _storage.read(key: _secureKey) ?? '').trim();
        if (secureToken.isNotEmpty) {
          return secureToken;
        }
      } on MissingPluginException {
        // Fallback untuk environment unit/widget test tanpa plugin native.
      } catch (e) {
        debugPrint('TokenStorageService read warning: $e');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final legacyToken = (prefs.getString(_legacyPrefsKey) ?? '').trim();
    if (legacyToken.isNotEmpty && _useSecureStorage) {
      try {
        await _storage.write(key: _secureKey, value: legacyToken);
        await prefs.remove(_legacyPrefsKey);
      } on MissingPluginException {
        // Biarkan di prefs pada environment test.
      } catch (e) {
        debugPrint('TokenStorageService migrate warning: $e');
      }
    }
    return legacyToken;
  }

  static Future<void> setToken(String token) async {
    final clean = token.trim();
    final prefs = await SharedPreferences.getInstance();

    if (clean.isEmpty) {
      await clearToken();
      return;
    }

    if (_useSecureStorage) {
      try {
        await _storage.write(key: _secureKey, value: clean);
        await prefs.remove(_legacyPrefsKey);
        return;
      } on MissingPluginException {
        // Fallback untuk environment unit/widget test.
      } catch (e) {
        debugPrint('TokenStorageService write warning: $e');
      }
    }

    await prefs.setString(_legacyPrefsKey, clean);
  }

  static Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_legacyPrefsKey);

    if (_useSecureStorage) {
      try {
        await _storage.delete(key: _secureKey);
      } on MissingPluginException {
        // Abaikan pada environment unit/widget test.
      } catch (e) {
        debugPrint('TokenStorageService delete warning: $e');
      }
    }
  }
}
