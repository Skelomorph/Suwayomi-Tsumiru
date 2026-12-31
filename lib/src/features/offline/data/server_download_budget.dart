// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: client -> server download requests are intentionally uncapped.
// The server owns source-fetch limits and delivery limits; this file only
// de-duplicates chapters already queued/pending so repeated catch-up passes
// do not resend the same requests.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';
import '../../manga_book/data/downloads/downloads_repository.dart';
import '../../manga_book/domain/downloads/downloads_model.dart';
import '../../manga_book/presentation/downloads/controller/downloads_controller.dart';
import 'offline_awaiting_server_downloads.dart';
import 'offline_database.dart';
import 'offline_runtime_storage.dart';

const kServerEnqueuePendingKey = 'mod_server_enqueue_pending_v1';
const kServerEnqueueTtlMs = 2 * 60 * 60 * 1000;
// Grace for a fresh pending chapter to appear in the live server queue map.
const kServerEnqueueQueueGraceMs = 90 * 1000;

/// Keep-rule catch-up must not re-send chapters that are already in the server queue.
@visibleForTesting
Set<int> excludeQueuedServerDownloadCandidates({
  required Set<int> candidates,
  required Iterable<int> queuedChapterIds,
}) => candidates.difference(queuedChapterIds.toSet());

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

/// How many server download requests this device is still waiting to see in
/// the server queue (used only for diagnostics/tests).
Future<int> serverEnqueuePendingCount(SharedPreferences prefs) async =>
    _readPending(prefs).length;

/// Drops settled, errored, or long-absent pending entries so repeated passes do
/// not resend the same requests.
@visibleForTesting
Map<int, int> pruneServerEnqueuePending({
  required Map<int, int> pending,
  required int nowMs,
  required Set<int> settledIds,
  required Set<int> queuedChapterIds,
  required Set<int> erroredChapterIds,
  Set<int> blockedChapterIds = const {},
  int ttlMs = kServerEnqueueTtlMs,
  int graceMs = kServerEnqueueQueueGraceMs,
}) {
  final out = <int, int>{};
  for (final entry in pending.entries) {
    final age = nowMs - entry.value;
    if (age > ttlMs) continue;
    if (settledIds.contains(entry.key)) continue;
    if (erroredChapterIds.contains(entry.key)) continue;
    if (blockedChapterIds.contains(entry.key)) continue;
    if (!queuedChapterIds.contains(entry.key) && age > graceMs) continue;
    out[entry.key] = entry.value;
  }
  return out;
}

/// Orders every candidate by chapter index then id. No budget/per-series cap is
/// applied here: the server enforces source concurrency and server -> device
/// limits. Optional legacy parameters are accepted so older callers/tests keep
/// compiling but are ignored.
@visibleForTesting
List<int> chooseServerDownloadIds({
  required Iterable<int> candidates,
  required Map<int, int> chapterIndex,
  int pendingCount = 0,
  int budget = 0,
  int perManga = 0,
  bool userInitiated = false,
  bool allowOverBudget = false,
}) {
  final sorted = candidates.toSet().toList()
    ..sort((a, b) {
      final ia = chapterIndex[a] ?? 1 << 30;
      final ib = chapterIndex[b] ?? 1 << 30;
      final cmp = ia.compareTo(ib);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
  return sorted;
}

/// Sends every requested chapter id to the server download queue, de-duplicated
/// only against chapters already pending/queued on the client. Explicit user
/// actions may pass [userInitiated] to bypass the queued-chapter de-dupe (for
/// example, to retry an errored queue row). There is no client-side cap.
Future<Set<int>> enqueueServerDownloadBatch(
  OfflineRead read,
  Iterable<int> ids, {
  bool userInitiated = false,
  bool allowOverBudget = false,
  int perManga = 0,
  int budget = 0,
  int ttlMs = kServerEnqueueTtlMs,
}) async {
  final runtime = read(offlineRuntimeStorageProvider);
  if (runtime == null) return {};
  final prefs = read(sharedPreferencesProvider);
  final now = DateTime.now().millisecondsSinceEpoch;
  final queue = read(downloadsMapProvider);

  var pending = _readPending(prefs);
  pending.removeWhere((_, ts) => now - ts > ttlMs);
  final pendingIds = pending.keys.toList();
  final settled = <int>{};
  if (pendingIds.isNotEmpty) {
    final rows = await runtime.db.chaptersByIds(pendingIds);
    for (final id in pendingIds) {
      final row = rows[id];
      if (row != null &&
          (row.serverIsDownloaded ||
              row.deviceState == OfflineDeviceState.downloaded)) {
        settled.add(id);
      }
    }
  }
  pending = pruneServerEnqueuePending(
    pending: pending,
    nowMs: now,
    settledIds: settled,
    queuedChapterIds: queue.keys.toSet(),
    erroredChapterIds: {
      for (final entry in queue.entries)
        if (entry.value.state == DownloadState.ERROR) entry.key,
    },
    ttlMs: ttlMs,
  );
  var candidates = ids.where((id) => id > 0).toSet()..removeAll(pending.keys);
  if (candidates.isEmpty) return {};
  if (!userInitiated) {
    candidates = excludeQueuedServerDownloadCandidates(
      candidates: candidates,
      queuedChapterIds: queue.keys,
    );
    if (candidates.isEmpty) return {};
  }
  final rows = await runtime.db.chaptersByIds(candidates.toList());
  final chapterIndex = <int, int>{
    for (final e in rows.entries) e.key: e.value.chapterIndex,
  };
  final selected = chooseServerDownloadIds(
    candidates: candidates,
    chapterIndex: chapterIndex,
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
