// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: bound server-side download requests so bulk keep-rule catch-up
// feeds the server a small rolling batch instead of queueing whole libraries.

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
const kServerEnqueueBudget = 12;
const kServerEnqueuePerManga = 3;
const kServerEnqueueTtlMs = 2 * 60 * 60 * 1000;
// Grace for a fresh pending chapter to appear in the live server queue map.
const kServerEnqueueQueueGraceMs = 90 * 1000;
const kParkedSourceCacheTtlMs = 30 * 1000;

int _parkedSourceCacheAtMs = 0;
Set<String> _parkedSourceCache = const {};

@visibleForTesting
void resetParkedSourceCacheForTest() {
  _parkedSourceCacheAtMs = 0;
  _parkedSourceCache = const {};
}

/// Keep-rule catch-up must not re-send chapters that are already in the server queue.
@visibleForTesting
Set<int> excludeQueuedServerDownloadCandidates({
  required Set<int> candidates,
  required Iterable<int> queuedChapterIds,
}) => candidates.difference(queuedChapterIds.toSet());

/// Keep-rule catch-up skips auto-enqueue for sources currently parked/blocked;
/// explicit user downloads still bypass this filter.
@visibleForTesting
Set<int> excludeParkedSourceCandidates({
  required Set<int> candidates,
  required Map<int, int> chapterMangaIds,
  required Map<int, String?> mangaSourceIds,
  required Set<String> parkedSourceIds,
}) {
  if (parkedSourceIds.isEmpty) return candidates;
  final blockedMangaIds = <int>{
    for (final entry in mangaSourceIds.entries)
      if (entry.value != null && parkedSourceIds.contains(entry.value))
        entry.key,
  };
  if (blockedMangaIds.isEmpty) return candidates;
  return candidates.where((id) {
    final mangaId = chapterMangaIds[id];
    return mangaId == null || !blockedMangaIds.contains(mangaId);
  }).toSet();
}

Future<Set<String>> _parkedSourceIds(OfflineRead read) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  if (_parkedSourceCacheAtMs > 0 &&
      now >= _parkedSourceCacheAtMs &&
      now - _parkedSourceCacheAtMs < kParkedSourceCacheTtlMs) {
    return _parkedSourceCache;
  }
  try {
    final summary = await read(
      downloadsRepositoryProvider,
    ).getDownloadQueueSummary();
    _parkedSourceCache = {
      for (final source in summary?.parkedSources ?? const []) source.sourceId,
    };
    _parkedSourceCacheAtMs = now;
  } catch (_) {
    // Keep the last known cache; on older servers parkedSources is empty.
  }
  return _parkedSourceCache;
}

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

/// Drops settled, errored, or long-absent pending obligations so they stop
/// blocking new keep-rule work long before the TTL expires.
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
    // Parked/paused/throttled queue rows stay in the server queue but must not
    // occupy the rolling enqueue budget and starve healthy sources.
    if (blockedChapterIds.contains(entry.key)) continue;
    if (!queuedChapterIds.contains(entry.key) && age > graceMs) continue;
    out[entry.key] = entry.value;
  }
  return out;
}

/// Picks next-up candidates (lowest chapter index first), capped per series and
/// by remaining device budget. Exposed for tests. [allowOverBudget] keeps the
/// per-series cap but still sends one batch when the rolling budget is full.
@visibleForTesting
List<int> chooseServerDownloadIds({
  required Iterable<int> candidates,
  required Map<int, int> chapterIndex,
  required int pendingCount,
  int budget = kServerEnqueueBudget,
  int perManga = kServerEnqueuePerManga,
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
  if (userInitiated) return sorted;
  final room = (budget - pendingCount).clamp(0, budget);
  final allowed = room > 0 ? room : (allowOverBudget ? perManga : 0);
  if (allowed <= 0) return const [];
  return sorted.take(perManga).take(allowed).toList();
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
  bool allowOverBudget = false,
  int perManga = kServerEnqueuePerManga,
  int budget = kServerEnqueueBudget,
  int ttlMs = kServerEnqueueTtlMs,
}) async {
  final runtime = read(offlineRuntimeStorageProvider);
  if (runtime == null) return {};
  final prefs = read(sharedPreferencesProvider);
  final now = DateTime.now().millisecondsSinceEpoch;
  final queue = read(downloadsMapProvider);
  final parkedSourceIds = await _parkedSourceIds(read);
  final blockedQueuedIds = {
    for (final entry in queue.entries)
      if ((entry.value.errorCode?.isNotEmpty ?? false) ||
          (entry.value.manga.source?.id != null &&
              parkedSourceIds.contains(entry.value.manga.source!.id)))
        entry.key,
  };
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
    blockedChapterIds: blockedQueuedIds,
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
  if (!userInitiated) {
    if (parkedSourceIds.isNotEmpty) {
      final mangaIds = {for (final row in rows.values) row.mangaId}.toList();
      final mangas = await runtime.db.mangasByIds(mangaIds);
      candidates = excludeParkedSourceCandidates(
        candidates: candidates,
        chapterMangaIds: {
          for (final entry in rows.entries) entry.key: entry.value.mangaId,
        },
        mangaSourceIds: {
          for (final entry in mangas.entries) entry.key: entry.value.sourceId,
        },
        parkedSourceIds: parkedSourceIds,
      );
      if (candidates.isEmpty) return {};
    }
  }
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
    allowOverBudget: allowOverBudget,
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
