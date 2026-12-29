// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: app lock (PIN + biometrics), recents/screenshot protection.

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../../global_providers/global_providers.dart';
import '../../auth/data/secure_credentials_provider.dart';

const kAppLockEnabledKey = 'mod_app_lock_enabled';
const kAppLockBiometricKey = 'mod_app_lock_biometric';
const kAppLockHideRecentsKey = 'mod_app_lock_hide_recents';
const kAppLockPinSecureKey = 'mod_app_lock_pin';

const _screenSecurityChannel = MethodChannel('tsumiru/screen_security');

class AppLockState {
  const AppLockState({
    this.initialized = false,
    this.enabled = false,
    this.locked = false,
    this.biometricEnabled = false,
    this.biometricAvailable = false,
    this.hideRecents = true,
    this.storageUnavailable = false,
  });

  final bool initialized;
  final bool enabled;
  final bool locked;
  final bool biometricEnabled;
  final bool biometricAvailable;
  final bool hideRecents;

  /// True while the app is lock-enabled but the PIN record could not be read.
  final bool storageUnavailable;

  AppLockState copyWith({
    bool? initialized,
    bool? enabled,
    bool? locked,
    bool? biometricEnabled,
    bool? biometricAvailable,
    bool? hideRecents,
    bool? storageUnavailable,
  }) => AppLockState(
    initialized: initialized ?? this.initialized,
    enabled: enabled ?? this.enabled,
    locked: locked ?? this.locked,
    biometricEnabled: biometricEnabled ?? this.biometricEnabled,
    biometricAvailable: biometricAvailable ?? this.biometricAvailable,
    hideRecents: hideRecents ?? this.hideRecents,
    storageUnavailable: storageUnavailable ?? this.storageUnavailable,
  );
}

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(
  AppLockController.new,
);

class AppLockController extends Notifier<AppLockState> {
  @override
  AppLockState build() {
    Future<void>.microtask(_load);
    return const AppLockState();
  }

  Future<void> _load() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final storage = ref.read(secureStorageProvider);
    final prefEnabled = prefs.getBool(kAppLockEnabledKey) ?? false;
    final pin = await readSecureWithStatus(storage, kAppLockPinSecureKey);
    // Fail closed when storage is temporarily unreadable; only treat as
    // disabled when storage succeeded and the PIN record is genuinely absent.
    final storageUnavailable = prefEnabled && pin.failed;
    final enabled = prefEnabled && (pin.failed || pin.value != null);
    final biometricAvailable = await _checkBiometricAvailable();
    final biometricEnabled =
        enabled &&
        biometricAvailable &&
        (prefs.getBool(kAppLockBiometricKey) ?? false);
    final hideRecents = prefs.getBool(kAppLockHideRecentsKey) ?? true;
    state = AppLockState(
      initialized: true,
      enabled: enabled,
      locked: enabled,
      biometricEnabled: biometricEnabled,
      biometricAvailable: biometricAvailable,
      hideRecents: hideRecents,
      storageUnavailable: storageUnavailable,
    );
    await _syncScreenSecurity();
  }

  String _newSalt() {
    final rng = Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  String _hash(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();

  Future<bool> _verify(String pin) async {
    final storage = ref.read(secureStorageProvider);
    final pinResult = await readSecureWithStatus(storage, kAppLockPinSecureKey);
    if (pinResult.failed) {
      state = state.copyWith(storageUnavailable: true);
      return false;
    }
    final stored = pinResult.value;
    if (stored == null) return false;
    final parts = stored.split(':');
    if (parts.length != 2) return false;
    final candidate = _hash(pin, parts[0]);
    if (candidate.length != parts[1].length) return false;
    var diff = 0;
    for (var i = 0; i < candidate.length; i++) {
      diff |= candidate.codeUnitAt(i) ^ parts[1].codeUnitAt(i);
    }
    if (diff == 0) {
      state = state.copyWith(storageUnavailable: false);
      return true;
    }
    return false;
  }

  /// Re-checks secure storage after a transient failure on the lock screen.
  Future<void> retryStorageRead() async {
    if (!state.enabled) return;
    final storage = ref.read(secureStorageProvider);
    final pin = await readSecureWithStatus(storage, kAppLockPinSecureKey);
    if (pin.failed) {
      state = state.copyWith(storageUnavailable: true);
      return;
    }
    if (pin.value == null) {
      // Storage is readable but the PIN record is gone: disable rather than
      // leaving the user permanently locked out.
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(kAppLockEnabledKey, false);
      await prefs.setBool(kAppLockBiometricKey, false);
      state = state.copyWith(
        enabled: false,
        locked: false,
        biometricEnabled: false,
        storageUnavailable: false,
      );
      await _syncScreenSecurity();
      return;
    }
    state = state.copyWith(storageUnavailable: false);
  }

  Future<bool> _storePin(String pin) async {
    final storage = ref.read(secureStorageProvider);
    final salt = _newSalt();
    return writeSecure(
      storage,
      kAppLockPinSecureKey,
      '$salt:${_hash(pin, salt)}',
    );
  }

  Future<bool> verifyPin(String pin) => _verify(pin);

  Future<bool> enableWithPin(String pin) async {
    if (!await _storePin(pin)) return false;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(kAppLockEnabledKey, true);
    state = state.copyWith(enabled: true, locked: false);
    await _syncScreenSecurity();
    return true;
  }

  Future<bool> setPin(String pin) async {
    if (!await _storePin(pin)) return false;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(kAppLockEnabledKey, true);
    state = state.copyWith(enabled: true, locked: false);
    return true;
  }

  Future<bool> disableWithPin(String pin) async {
    if (!await _verify(pin)) return false;
    final prefs = ref.read(sharedPreferencesProvider);
    final storage = ref.read(secureStorageProvider);
    await prefs.setBool(kAppLockEnabledKey, false);
    await prefs.setBool(kAppLockBiometricKey, false);
    await writeSecure(storage, kAppLockPinSecureKey, null);
    state = state.copyWith(
      enabled: false,
      locked: false,
      biometricEnabled: false,
    );
    await _syncScreenSecurity();
    return true;
  }

  Future<void> setBiometricEnabled(bool value) async {
    if (value && !state.biometricAvailable) return;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(kAppLockBiometricKey, value);
    state = state.copyWith(biometricEnabled: value);
  }

  Future<void> setHideRecents(bool value) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(kAppLockHideRecentsKey, value);
    state = state.copyWith(hideRecents: value);
    await _syncScreenSecurity();
  }

  void lockNow() {
    if (state.enabled && !state.locked) {
      state = state.copyWith(locked: true);
    }
  }

  Future<bool> unlockWithPin(String pin) async {
    final ok = await _verify(pin);
    if (ok) state = state.copyWith(locked: false, storageUnavailable: false);
    return ok;
  }

  Future<bool> authenticateDeviceBiometric() async {
    if (!state.biometricAvailable) return false;
    try {
      final auth = LocalAuthentication();
      return await auth.authenticate(
        localizedReason: 'Unlock Tsumiru',
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometric() async {
    if (!state.biometricEnabled || !state.biometricAvailable) return false;
    final ok = await authenticateDeviceBiometric();
    if (ok) state = state.copyWith(locked: false);
    return ok;
  }

  Future<bool> _checkBiometricAvailable() async {
    if (kIsWeb) return false;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    try {
      final auth = LocalAuthentication();
      if (!await auth.isDeviceSupported()) return false;
      if (!await auth.canCheckBiometrics) return false;
      final types = await auth.getAvailableBiometrics();
      return types.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _syncScreenSecurity() async {
    if (kIsWeb) return;
    try {
      await _screenSecurityChannel.invokeMethod<void>('setSecure', {
        'enabled': state.enabled && state.hideRecents,
      });
    } on MissingPluginException {
      // Platform channel is optional (desktop/web/unsupported builds).
    } catch (_) {}
  }
}
