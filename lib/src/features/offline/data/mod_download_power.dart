// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: Wi-Fi / charging / battery-saver policy for automatic device sync
// and on-device downloads.

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';

const kModChargingOnlyKey = 'mod_download_charging_only';
const kModBatterySaverPauseKey = 'mod_download_battery_saver_pause';
const kModSyncWifiOnlyKey = 'mod_sync_wifi_only';

bool modChargingOnlyOf(SharedPreferences prefs) =>
    prefs.getBool(kModChargingOnlyKey) ?? false;

bool modBatterySaverPauseOf(SharedPreferences prefs) =>
    prefs.getBool(kModBatterySaverPauseKey) ?? false;

bool modSyncWifiOnlyOf(SharedPreferences prefs) =>
    prefs.getBool(kModSyncWifiOnlyKey) ?? false;

class ModChargingOnly extends Notifier<bool> {
  @override
  bool build() => modChargingOnlyOf(ref.read(sharedPreferencesProvider));

  Future<void> set(bool value) async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(kModChargingOnlyKey, value);
    state = value;
  }
}

final modChargingOnlyProvider = NotifierProvider<ModChargingOnly, bool>(
  ModChargingOnly.new,
);

class ModBatterySaverPause extends Notifier<bool> {
  @override
  bool build() => modBatterySaverPauseOf(ref.read(sharedPreferencesProvider));

  Future<void> set(bool value) async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(kModBatterySaverPauseKey, value);
    state = value;
  }
}

final modBatterySaverPauseProvider =
    NotifierProvider<ModBatterySaverPause, bool>(ModBatterySaverPause.new);

class ModSyncWifiOnly extends Notifier<bool> {
  @override
  bool build() => modSyncWifiOnlyOf(ref.read(sharedPreferencesProvider));

  Future<void> set(bool value) async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(kModSyncWifiOnlyKey, value);
    state = value;
  }
}

final modSyncWifiOnlyProvider = NotifierProvider<ModSyncWifiOnly, bool>(
  ModSyncWifiOnly.new,
);

typedef PowerStateProbe =
    Future<({bool charging, bool batterySaver})> Function();
typedef WifiProbe = Future<bool> Function();

Future<({bool charging, bool batterySaver})> probeDevicePowerState() async {
  // Default to permissive on platforms where battery state is unavailable so
  // a missing plugin cannot strand downloads forever.
  var charging = true;
  var saver = false;
  try {
    final battery = Battery();
    final state = await battery.batteryState;
    charging = state == BatteryState.charging || state == BatteryState.full;
  } catch (_) {}
  try {
    saver = await Battery().isInBatterySaveMode;
  } catch (_) {}
  return (charging: charging, batterySaver: saver);
}

Future<bool> probeUnmeteredNetwork() async {
  try {
    final results = await Connectivity().checkConnectivity();
    return results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
  } catch (_) {
    // Unknown connectivity should not silently bypass Wi-Fi-only.
    return false;
  }
}

Stream<Object?> devicePowerChangeStream() => Battery().onBatteryStateChanged;

/// Returns `charging` or `battery_saver` when downloads are currently blocked
/// by the user's power policy, otherwise null.
Future<String?> downloadPowerRestriction(
  SharedPreferences prefs, {
  PowerStateProbe? probe,
}) async {
  final requireCharging = modChargingOnlyOf(prefs);
  final pauseOnSaver = modBatterySaverPauseOf(prefs);
  if (!requireCharging && !pauseOnSaver) return null;
  final state = await (probe ?? probeDevicePowerState)();
  if (requireCharging && !state.charging) return 'charging';
  if (pauseOnSaver && state.batterySaver) return 'battery_saver';
  return null;
}

/// Returns a reason when automatic device sync should be skipped now.
Future<String?> automaticSyncRestriction(
  SharedPreferences prefs, {
  PowerStateProbe? powerProbe,
  WifiProbe? wifiProbe,
}) async {
  if (modSyncWifiOnlyOf(prefs) &&
      !await (wifiProbe ?? probeUnmeteredNetwork)()) {
    return 'wifi';
  }
  return downloadPowerRestriction(prefs, probe: powerProbe);
}
