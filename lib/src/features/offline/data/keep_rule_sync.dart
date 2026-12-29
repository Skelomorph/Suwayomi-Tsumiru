// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: share per-series keep rules across synced devices.

import 'dart:convert';
import 'dart:math' as math;

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';
import '../../../utils/crash/diagnostics.dart';
import 'offline_chapter_catchup.dart';
import 'offline_database.dart';
import 'offline_runtime_storage.dart';

const kKeepRuleSyncStateKey = 'mod_keep_rules_sync_v1';

class KeepRuleSyncEntry {
  const KeepRuleSyncEntry({
    required this.mangaId,
    required this.rule,
    required this.count,
    required this.updatedAt,
  });

  final int mangaId;
  final OfflineKeepRule rule;
  final int count;
  final int updatedAt;

  Map<String, Object?> toPayload() => {
    'mangaId': mangaId,
    'rule': rule.name,
    'keepUnreadCount': count,
    'updatedAt': updatedAt,
  };

  Map<String, Object?> toStorage() => {
    'rule': rule.name,
    'count': count,
    'updatedAt': updatedAt,
  };
}

int _nextTimestamp(int previous) =>
    math.max(DateTime.now().millisecondsSinceEpoch, previous + 1);

Map<int, KeepRuleSyncEntry> readKeepRuleSyncState(SharedPreferences prefs) {
  final raw = prefs.getString(kKeepRuleSyncStateKey);
  if (raw == null || raw.isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    final rules = OfflineKeepRule.values.asNameMap();
    final result = <int, KeepRuleSyncEntry>{};
    for (final entry in decoded.entries) {
      final mangaId = int.tryParse('${entry.key}');
      final value = entry.value;
      if (mangaId == null || value is! Map) continue;
      final rule = rules[value['rule']?.toString()];
      final updatedAt = (value['updatedAt'] as num?)?.toInt();
      if (rule == null || updatedAt == null) continue;
      final count = ((value['count'] as num?)?.toInt() ?? 3).clamp(1, 1000);
      result[mangaId] = KeepRuleSyncEntry(
        mangaId: mangaId,
        rule: rule,
        count: count,
        updatedAt: updatedAt,
      );
    }
    return result;
  } catch (_) {
    return {};
  }
}

Future<void> _writeKeepRuleSyncState(
  SharedPreferences prefs,
  Map<int, KeepRuleSyncEntry> entries,
) => prefs.setString(
  kKeepRuleSyncStateKey,
  jsonEncode({
    for (final entry in entries.entries)
      '${entry.key}': entry.value.toStorage(),
  }),
);

/// Records a local rule edit so the next sync publishes it to other devices.
Future<void> recordKeepRuleChange(
  SharedPreferences prefs,
  int mangaId,
  OfflineKeepRule rule,
  int count,
) async {
  final entries = readKeepRuleSyncState(prefs);
  final previous = entries[mangaId]?.updatedAt ?? 0;
  entries[mangaId] = KeepRuleSyncEntry(
    mangaId: mangaId,
    rule: rule,
    count: count.clamp(1, 1000),
    updatedAt: _nextTimestamp(previous),
  );
  await _writeKeepRuleSyncState(prefs, entries);
}

/// Seeds metadata for rules that predate cross-device sync and returns the
/// complete local rule set (including off tombstones) for a device sync.
Future<List<Map<String, Object?>>> collectLocalKeepRulesForSync(
  SharedPreferences prefs,
  OfflineDatabase db,
) async {
  final entries = readKeepRuleSyncState(prefs);
  final mangas = await db.libraryManga();
  var dirty = false;
  for (final manga in mangas) {
    final current = entries[manga.id];
    if (manga.keepRule == OfflineKeepRule.off) {
      if (current != null && current.rule != OfflineKeepRule.off) {
        entries[manga.id] = KeepRuleSyncEntry(
          mangaId: manga.id,
          rule: OfflineKeepRule.off,
          count: manga.keepUnreadCount,
          updatedAt: _nextTimestamp(current.updatedAt),
        );
        dirty = true;
      }
      continue;
    }
    if (current == null ||
        current.rule != manga.keepRule ||
        current.count != manga.keepUnreadCount) {
      entries[manga.id] = KeepRuleSyncEntry(
        mangaId: manga.id,
        rule: manga.keepRule,
        count: manga.keepUnreadCount,
        updatedAt: _nextTimestamp(current?.updatedAt ?? 0),
      );
      dirty = true;
    }
  }
  if (dirty) await _writeKeepRuleSyncState(prefs, entries);
  final sorted = entries.values.toList()
    ..sort((a, b) => a.mangaId.compareTo(b.mangaId));
  return [for (final entry in sorted) entry.toPayload()];
}

/// Applies newer merged rules from the server and reconciles affected series.
/// Returns the manga ids whose local keep configuration changed.
Future<Set<int>> applyMergedKeepRules(
  ProviderContainer container,
  Map<String, Object?>? response,
) async {
  final runtime = container.read(offlineRuntimeStorageProvider);
  final merged = response?['mergedKeepRules'];
  if (runtime == null || merged is! List || merged.isEmpty) return const {};
  final serverMod = response?['serverMod'];
  if (serverMod is Map) {
    final caps = serverMod['capabilities'];
    if (caps is List && !caps.map((c) => c.toString()).contains('keepRules')) {
      return const {};
    }
  } else if (response?.containsKey('mergedKeepRules') != true) {
    // Older server mods without mergedKeepRules do not support keep-rule sync.
    return const {};
  }
  final prefs = container.read(sharedPreferencesProvider);
  final entries = readKeepRuleSyncState(prefs);
  final rules = OfflineKeepRule.values.asNameMap();
  final changed = <int>{};
  var dirty = false;
  for (final raw in merged) {
    if (raw is! Map) continue;
    final mangaId = (raw['mangaId'] as num?)?.toInt();
    final rule = rules[raw['rule']?.toString()];
    final updatedAt = (raw['updatedAt'] as num?)?.toInt();
    if (mangaId == null || mangaId <= 0 || rule == null || updatedAt == null) {
      continue;
    }
    final count = ((raw['keepUnreadCount'] as num?)?.toInt() ?? 3).clamp(
      1,
      1000,
    );
    final local = entries[mangaId];
    if (local != null && local.updatedAt >= updatedAt) continue;
    // Wait for the library mirror before applying; a later sync retries.
    final manga = await runtime.db.mangaById(mangaId);
    if (manga == null) continue;
    entries[mangaId] = KeepRuleSyncEntry(
      mangaId: mangaId,
      rule: rule,
      count: count,
      updatedAt: updatedAt,
    );
    dirty = true;
    if (manga.keepRule != rule || manga.keepUnreadCount != count) {
      await runtime.db.setKeepRule(mangaId, rule, count);
      changed.add(mangaId);
    }
  }
  if (dirty) await _writeKeepRuleSyncState(prefs, entries);
  if (changed.isNotEmpty) {
    try {
      await syncAndReconcileMangaSet(container, changed, userInitiated: true);
    } catch (error) {
      recordDiagnostic(
        '[${DateTime.now().toIso8601String()}] keep-rule-sync: '
        'reconcile failed for ${changed.join(',')}: $error\n',
      );
    }
  }
  return changed;
}
