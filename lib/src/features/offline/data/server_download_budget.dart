// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: bound server-side download requests so bulk keep-rule catch-up
// feeds the server a small rolling batch instead of queueing whole libraries.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';
import '../../manga_book/data/downloads/downloads_repository.dart';
import 'offline_awaiting_server_downloads.dart';
import 'offline_database.dart';
import 'offline_runtime_storage.dart';

const kServerEnqueuePendingKey = 'mod_server_enqueue_pending_v1';
const kServerEnqueueBudget = 12;
const kServerEnqueuePerManga = 3;
const kServerEnqueueTtlMs = 2 * 60 * 60 * 1000;

Map<int, int> _readPending(SharedPreferences prefs) {
  final raw = prefs.getString(kServerEnqueuePendingKey);
  if (raw == null || raw.isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    final out = <int, int>{};
    for (final entry in decoded.entries) {
      final id = int.tryParse('${entry.key}');
      final ts = (entry.value as num?)?.toInt();
      if (id != null && id > 0 && ts != null) out[id] = ts;
    }
    return out;
  } catch (_) {
    return {};
  }
}

Future<void> _writePending(SharedPreferences prefs, Map<int, int> pending) =>
    prefs.setString(
      kServerEnqueuePendingKey,
      jsonEncode({for (final e in pending.entries) '${e.key}': e.value}),
    );

/// How many server downloads this device currently has in flight (including
/// those still waiting on the server queue). Exposed for tests/UI.
Future<int> serverEnqueuePendingCount(SharedPreferences prefs) async =>
    _readPending(prefs).length;

/// Picks next-up candidates (lowest chapter index first), capped per series and
/// by remaining device budget. Exposed for tests.
@visibleForTesting
List<int> chooseServerDownloadIds({
  required Iterable<int> candidates,
  required Map<int, int> chapterIndex,
  required int pendingCount,
  int budget = kServerEnqueueBudget,
  int perManga = kServerEnqueuePerManga,
  bool userInitiated = false,
}) {
  final sorted = candidates.toSet().toList()
    ..sort((a, b) {
      final ia = chapterIndex[a] ?? 1 << 30;
      final ib = chapterIndex[b] ?? 1 << 30;
      final cmp = ia.compareTo(ib);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
  if (userInitiated) return sorted;
  final room = (budget - pendingCount).clamp(0, budget);
  if (room <= 0) return const [];
  return sorted.take(perManga).take(room).toList();
}

/// Enqueues up to [perManga] new chapters from [ids] while keeping at most
/// [budget] server-download obligations for this device. Pending entries are
/// cleared once the server reports the chapter downloaded (or after the TTL).
///
/// Explicit user actions may pass [userInitiated]: true to bypass the limits
/// for the requested chapter(s).
Future<Set<int>> enqueueServerDownloadBatch(
  OfflineRead read,
  Iterable<int> ids, {
  bool userInitiated = false,
  int perManga = kServerEnqueuePerManga,
  int budget = kServerEnqueueBudget,
  int ttlMs = kServerEnqueueTtlMs,
}) async {
  final runtime = read(offlineRuntimeStorageProvider);
  if (runtime == null) return {};
  final prefs = read(sharedPreferencesProvider);
  final now = DateTime.now().millisecondsSinceEpoch;
  final pending = _readPending(prefs);
  pending.removeWhere((_, ts) => now - ts > ttlMs);
  final pendingIds = pending.keys.toList();
  if (pendingIds.isNotEmpty) {
    final rows = await runtime.db.chaptersByIds(pendingIds);
    final settled = <int>{};
    for (final id in pendingIds) {
      final row = rows[id];
      if (row != null &&
          (row.serverIsDownloaded ||
              row.deviceState == OfflineDeviceState.downloaded)) {
        settled.add(id);
      }
    }
    for (final id in settled) {
      pending.remove(id);
    }
  }
  var candidates = ids.where((id) => id > 0).toSet()..removeAll(pending.keys);
  if (candidates.isEmpty) return {};
  final rows = await runtime.db.chaptersByIds(candidates.toList());
  final chapterIndex = <int, int>{
    for (final e in rows.entries) e.key: e.value.chapterIndex,
  };
  final selected = chooseServerDownloadIds(
    candidates: candidates,
    chapterIndex: chapterIndex,
    pendingCount: pending.length,
    budget: budget,
    perManga: perManga,
    userInitiated: userInitiated,
  );
  if (selected.isEmpty) return {};
  await read(
    downloadsRepositoryProvider,
  ).addChaptersBatchToDownloadQueue(selected);
  for (final id in selected) {
    pending[id] = now;
  }
  await _writePending(prefs, pending);
  return selected.toSet();
}
