// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: stable non-secret device identifier for mod API and distribution headers.

import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

const kModDeviceIdKey = 'mod_device_id';

Future<String> loadOrCreateModDeviceId(SharedPreferences prefs) async {
  final saved = prefs.getString(kModDeviceIdKey);
  if (saved != null && saved.length >= 8) return saved;
  final rng = Random.secure();
  final id = List.generate(16, (_) => rng.nextInt(16).toRadixString(16)).join();
  await prefs.setString(kModDeviceIdKey, id);
  return id;
}
