import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'storage_service.dart';

/// Fingerprint unlock on Android.
///
/// The vault's data key is kept in Android's hardware keystore under a key
/// that needs a fresh fingerprint (or the phone's own screen lock) for every
/// read. The passphrase itself is never stored. Changing the passphrase
/// keeps the same data key, so fingerprint unlock keeps working; restoring
/// or resetting the vault makes the stored key stale, and the app then
/// falls back to the passphrase.
class BiometricUnlock extends ValueNotifier<bool> {
  BiometricUnlock._() : super(false);
  static final instance = BiometricUnlock._();

  static const _flag = 'biometric_unlock_on';
  static const _secretName = 'vault_data_key';

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions.biometric(
      enforceBiometrics: true,
      requireBiometricsPerOperation: true,
      biometricPromptTitle: 'Open FamilyVault',
      biometricPromptSubtitle: 'Use your fingerprint or screen lock',
      biometricPromptNegativeButton: 'Use passphrase',
    ),
  );

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    value = supported && (prefs.getBool(_flag) ?? false);
  }

  /// Saves the open vault's key behind the fingerprint. Returns an error
  /// message, or null on success.
  Future<String?> enable() async {
    if (!supported) return 'Fingerprint unlock works in the Android app.';
    final key = await StorageService.instance.currentDataKeyBytes();
    if (key == null) return 'Open the vault first.';
    try {
      await _storage.write(key: _secretName, value: base64Encode(key));
    } catch (e) {
      return 'This phone has no fingerprint or screen lock set up, or it was cancelled.';
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_flag, true);
    value = true;
    return null;
  }

  Future<void> disable() async {
    try {
      await _storage.delete(key: _secretName);
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_flag, false);
    value = false;
  }

  /// Shows the fingerprint prompt and opens the vault. Returns true if the
  /// vault is now open; false if cancelled, or if the stored key no longer
  /// fits (in which case fingerprint unlock is switched off).
  Future<bool> unlock() async {
    if (!value) return false;
    String? stored;
    try {
      stored = await _storage.read(key: _secretName);
    } catch (_) {
      return false; // cancelled or failed prompt
    }
    if (stored == null) {
      await disable();
      return false;
    }
    final ok = await StorageService.instance.unlockWithDataKey(base64Decode(stored));
    if (!ok) await disable();
    return ok;
  }
}
