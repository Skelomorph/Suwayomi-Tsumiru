// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: queue scheduling limits (max queued chapters + download window).

import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';

const kQueueMaxChaptersPref = 'mod_queue_max_chapters';
const kDownloadWindowEnabledPref = 'mod_download_window_enabled';
const kDownloadWindowStartPref = 'mod_download_window_start';
const kDownloadWindowEndPref = 'mod_download_window_end';

const kDefaultQueueMaxChapters = 50;

/// Server-controlled defaults for server -> device download scheduling.
/// Missing/zero/negative values mean unlimited on the client; the server sends
/// its own defaults in the mod sync response.
class ClientDownloadLimits {
  const ClientDownloadLimits({
    this.maxActiveSeries,
    this.chaptersPerSeries,
    this.pendingPerSeries,
    this.queueMaxChapters,
  });

  final int? maxActiveSeries;
  final int? chaptersPerSeries;
  final int? pendingPerSeries;
  final int? queueMaxChapters;

  static const unlimited = ClientDownloadLimits();

  int get effectiveMaxActiveSeries =>
      (maxActiveSeries != null && maxActiveSeries! > 0)
      ? maxActiveSeries!
      : (1 << 20);
  int get effectiveChaptersPerSeries =>
      (chaptersPerSeries != null && chaptersPerSeries! > 0)
      ? chaptersPerSeries!
      : (1 << 20);
  int get effectivePendingPerSeries =>
      (pendingPerSeries != null && pendingPerSeries! > 0)
      ? pendingPerSeries!
      : (1 << 20);
  int get effectiveMaxActiveChapters =>
      effectiveMaxActiveSeries * effectiveChaptersPerSeries;

  bool get isUnlimited =>
      maxActiveSeries == null &&
      chaptersPerSeries == null &&
      pendingPerSeries == null &&
      queueMaxChapters == null;
}

const kClientDownloadLimitsKey = 'mod_client_download_limits_v1';

ClientDownloadLimits readClientDownloadLimits(SharedPreferences prefs) {
  final raw = prefs.getString(kClientDownloadLimitsKey);
  if (raw == null || raw.isEmpty) return ClientDownloadLimits.unlimited;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return ClientDownloadLimits.unlimited;
    int? read(String key) {
      final value = decoded[key];
      return value is num ? value.toInt() : int.tryParse('$value');
    }
    return ClientDownloadLimits(
      maxActiveSeries: read('maxActiveSeries'),
      chaptersPerSeries: read('chaptersPerSeries'),
      pendingPerSeries: read('pendingPerSeries'),
      queueMaxChapters: read('queueMaxChapters'),
    );
  } catch (_) {
    return ClientDownloadLimits.unlimited;
  }
}

Future<void> saveClientDownloadLimits(
  SharedPreferences prefs,
  Map<String, Object?>? raw,
) async {
  if (raw == null) {
    await prefs.remove(kClientDownloadLimitsKey);
    return;
  }
  int? read(String key) {
    final value = raw[key];
    final parsed = value is num ? value.toInt() : int.tryParse('$value');
    return (parsed != null && parsed > 0) ? parsed : null;
  }
  final limits = <String, int>{};
  for (final key in const [
    'maxActiveSeries',
    'chaptersPerSeries',
    'pendingPerSeries',
    'queueMaxChapters',
  ]) {
    final value = read(key);
    if (value != null) limits[key] = value;
  }
  if (limits.isEmpty) {
    await prefs.remove(kClientDownloadLimitsKey);
  } else {
    await prefs.setString(kClientDownloadLimitsKey, jsonEncode(limits));
  }
}

/// Auto keep-rule queueing keeps at most this many pending chapters per series
/// so the device queue spans several series instead of filling from one.
const kAutoQueuePerSeries = 3;

int queueMaxChaptersOf(SharedPreferences prefs) {
  final explicit = prefs.getInt(kQueueMaxChaptersPref);
  final serverLimit = readClientDownloadLimits(prefs).queueMaxChapters;
  if (serverLimit != null && serverLimit > 0) {
    final capped = serverLimit.clamp(0, 100);
    final local = explicit?.clamp(0, 100);
    if (local == null || local == 0) return capped;
    return local < capped ? local : capped;
  }
  return explicit == null ? 0 : explicit.clamp(0, 100);
}

/// Null means unlimited; otherwise how many more chapters may enter the queue.
int? availableQueueSlots({
  required int maxQueued,
  required int queuedPlusDownloading,
}) => maxQueued <= 0
    ? null
    : (maxQueued - queuedPlusDownloading).clamp(0, maxQueued);

bool downloadWindowEnabledOf(SharedPreferences prefs) =>
    prefs.getBool(kDownloadWindowEnabledPref) ?? false;

int downloadWindowStartOf(SharedPreferences prefs) =>
    (prefs.getInt(kDownloadWindowStartPref) ?? 0).clamp(0, 23);

int downloadWindowEndOf(SharedPreferences prefs) =>
    (prefs.getInt(kDownloadWindowEndPref) ?? 6).clamp(0, 23);

/// Equal start/end hours mean the window is disabled (always allowed).
bool isWithinDownloadWindow(SharedPreferences prefs, {DateTime? at}) {
  if (!downloadWindowEnabledOf(prefs)) return true;
  final start = downloadWindowStartOf(prefs);
  final end = downloadWindowEndOf(prefs);
  if (start == end) return true;
  final hour = (at ?? DateTime.now()).hour;
  if (start < end) return hour >= start && hour < end;
  return hour >= start || hour < end;
}

DateTime? nextDownloadWindowStart(SharedPreferences prefs, DateTime now) {
  if (!downloadWindowEnabledOf(prefs)) return null;
  final start = downloadWindowStartOf(prefs);
  final end = downloadWindowEndOf(prefs);
  if (start == end) return null;
  if (isWithinDownloadWindow(prefs, at: now)) return null;
  var candidate = DateTime(now.year, now.month, now.day, start);
  if (!candidate.isAfter(now)) {
    candidate = candidate.add(const Duration(days: 1));
  }
  return candidate;
}

/// Next instant the window opens or closes, whichever comes first.
DateTime? nextDownloadWindowBoundary(SharedPreferences prefs, DateTime now) {
  if (!downloadWindowEnabledOf(prefs)) return null;
  final start = downloadWindowStartOf(prefs);
  final end = downloadWindowEndOf(prefs);
  if (start == end) return null;
  if (!isWithinDownloadWindow(prefs, at: now)) {
    return nextDownloadWindowStart(prefs, now);
  }
  var boundary = DateTime(now.year, now.month, now.day, end);
  if (!boundary.isAfter(now)) {
    boundary = boundary.add(const Duration(days: 1));
  }
  return boundary;
}

class QueueMaxChapters extends Notifier<int> {
  @override
  int build() => queueMaxChaptersOf(ref.read(sharedPreferencesProvider));

  Future<void> set(int value) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(kQueueMaxChaptersPref, value.clamp(0, 100));
    state = queueMaxChaptersOf(prefs);
  }
}

final queueMaxChaptersProvider = NotifierProvider<QueueMaxChapters, int>(
  QueueMaxChapters.new,
);

class DownloadWindowEnabled extends Notifier<bool> {
  @override
  bool build() => downloadWindowEnabledOf(ref.read(sharedPreferencesProvider));

  Future<void> set(bool value) async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(kDownloadWindowEnabledPref, value);
    state = value;
  }
}

final downloadWindowEnabledProvider =
    NotifierProvider<DownloadWindowEnabled, bool>(DownloadWindowEnabled.new);

class DownloadWindowStart extends Notifier<int> {
  @override
  int build() => downloadWindowStartOf(ref.read(sharedPreferencesProvider));

  Future<void> set(int value) async {
    await ref
        .read(sharedPreferencesProvider)
        .setInt(kDownloadWindowStartPref, value.clamp(0, 23));
    state = value.clamp(0, 23);
  }
}

final downloadWindowStartProvider = NotifierProvider<DownloadWindowStart, int>(
  DownloadWindowStart.new,
);

class DownloadWindowEnd extends Notifier<int> {
  @override
  int build() => downloadWindowEndOf(ref.read(sharedPreferencesProvider));

  Future<void> set(int value) async {
    await ref
        .read(sharedPreferencesProvider)
        .setInt(kDownloadWindowEndPref, value.clamp(0, 23));
    state = value.clamp(0, 23);
  }
}

final downloadWindowEndProvider = NotifierProvider<DownloadWindowEnd, int>(
  DownloadWindowEnd.new,
);
