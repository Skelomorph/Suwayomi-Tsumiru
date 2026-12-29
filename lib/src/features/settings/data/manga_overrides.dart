// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: per-series overrides for notifications and background downloads.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const kMangaOverridesKey = 'mod_manga_overrides_v1';

class MangaOverrides {
  const MangaOverrides({
    this.muteNotifications = false,
    this.backgroundDownloads = true,
  });

  final bool muteNotifications;
  final bool backgroundDownloads;

  MangaOverrides copyWith({bool? muteNotifications, bool? backgroundDownloads}) =>
      MangaOverrides(
        muteNotifications: muteNotifications ?? this.muteNotifications,
        backgroundDownloads: backgroundDownloads ?? this.backgroundDownloads,
      );
}

Map<int, MangaOverrides> readMangaOverrides(SharedPreferences prefs) {
  final raw = prefs.getString(kMangaOverridesKey);
  if (raw == null || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    final out = <int, MangaOverrides>{};
    for (final entry in decoded.entries) {
      final id = int.tryParse('${entry.key}');
      final value = entry.value;
      if (id == null || value is! Map) continue;
      out[id] = MangaOverrides(
        muteNotifications: value['mute'] == true,
        backgroundDownloads: value['bg'] != false,
      );
    }
    return out;
  } catch (_) {
    return const {};
  }
}

MangaOverrides mangaOverridesFor(SharedPreferences prefs, int mangaId) =>
    readMangaOverrides(prefs)[mangaId] ?? const MangaOverrides();

Set<int> mutedNotificationMangaIds(SharedPreferences prefs) => {
  for (final entry in readMangaOverrides(prefs).entries)
    if (entry.value.muteNotifications) entry.key,
};

Future<void> writeMangaOverride(
  SharedPreferences prefs,
  int mangaId, {
  bool? muteNotifications,
  bool? backgroundDownloads,
}) async {
  final current = Map<int, MangaOverrides>.from(readMangaOverrides(prefs));
  final prev = current[mangaId] ?? const MangaOverrides();
  final next = prev.copyWith(
    muteNotifications: muteNotifications,
    backgroundDownloads: backgroundDownloads,
  );
  if (!next.muteNotifications && next.backgroundDownloads) {
    current.remove(mangaId);
  } else {
    current[mangaId] = next;
  }
  final encoded = {
    for (final e in current.entries)
      '${e.key}': {
        'mute': e.value.muteNotifications,
        'bg': e.value.backgroundDownloads,
      },
  };
  await prefs.setString(kMangaOverridesKey, jsonEncode(encoded));
}
