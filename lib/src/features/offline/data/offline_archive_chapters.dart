// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: server-to-device archive fast path + device download confirmations.
// Archived chapters are already stored on the server, so devices can pull them
// directly without the source queue budget; after a device finishes one it sends
// a small batched confirmation so the server can purge its restored copy early.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../constants/endpoints.dart';
import '../../../constants/enum.dart';
import '../../../global_providers/global_providers.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/logger/logger.dart';
import '../../auth/data/auth_credentials_store.dart';
import '../../auth/data/custom_headers_store.dart';
import '../../settings/presentation/server/widget/client/server_port_tile/server_port_tile.dart';
import '../../settings/presentation/server/widget/client/server_url_tile/server_url_tile.dart';
import '../../settings/presentation/server/widget/credential_popup/credentials_popup.dart';
import 'offline_awaiting_server_downloads.dart';

const kArchiveConfirmPendingKey = 'mod_archive_confirm_pending_v1';
const _archiveChaptersTtl = Duration(seconds: 60);
const _archiveConfirmBatchSize = 100;

Set<int> _cachedArchivedChapterIds = const {};
DateTime? _cachedArchivedAt;
Future<void>? _confirmFlush;
bool _confirmFlushAgain = false;
Timer? _confirmDebounce;

const _archiveConfirmDebounce = Duration(seconds: 2);

void resetArchiveChapterCacheForTest() {
  _cachedArchivedChapterIds = const {};
  _cachedArchivedAt = null;
  _confirmFlush = null;
  _confirmFlushAgain = false;
  _confirmDebounce?.cancel();
  _confirmDebounce = null;
}

String _modBase(OfflineRead read) => Endpoints.baseApi(
  baseUrl: read(serverUrlProvider),
  port: read(serverPortProvider),
  addPort: read(serverPortToggleProvider).ifNull(),
  appendApiToUrl: false,
).replaceAll(RegExp(r'/+$'), '');

Map<String, String> _modHeaders(OfflineRead read) {
  final headers = <String, String>{'Content-Type': 'application/json'};
  final authType = read(authTypeKeyProvider);
  final basicToken = read(credentialsProvider).value;
  final creds = read(authCredentialsStoreProvider).value;
  if (authType == AuthType.basic && basicToken != null) {
    headers['Authorization'] = basicToken;
  } else if (authType == AuthType.simpleLogin) {
    final cookie = creds?.simpleLoginCookieHeader;
    if (cookie != null) headers.addAll(cookie);
  } else if (authType == AuthType.uiLogin &&
      (creds?.uiAccessToken?.isNotEmpty ?? false)) {
    headers['Authorization'] = 'Bearer ${creds!.uiAccessToken}';
  }
  final extra = read(customHttpHeadersProvider).value;
  if (extra != null) applyCustomHeaders(headers, extra);
  return headers;
}

/// Archived chapter ids when the server archive is enabled and available;
/// otherwise an empty set so callers keep the normal server-queue path.
Future<Set<int>> loadArchivedChapterIds(
  OfflineRead read, {
  bool force = false,
}) async {
  final now = DateTime.now();
  final cachedAt = _cachedArchivedAt;
  if (!force &&
      cachedAt != null &&
      now.difference(cachedAt) < _archiveChaptersTtl) {
    return _cachedArchivedChapterIds;
  }
  try {
    final res = await http
        .get(
          Uri.parse('${_modBase(read)}/api/v1/mod/archive/chapters'),
          headers: _modHeaders(read),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) return const {};
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) return const {};
    if (decoded['enabled'] == false) {
      _cachedArchivedChapterIds = const {};
      _cachedArchivedAt = now;
      return const {};
    }
    if (decoded['enabled'] != true || decoded['available'] != true) {
      return const {};
    }
    final raw = decoded['chapterIds'];
    if (raw is! List) return const {};
    final ids = <int>{
      for (final entry in raw)
        if (entry is num && entry > 0) entry.toInt(),
    };
    _cachedArchivedChapterIds = ids;
    _cachedArchivedAt = now;
    return ids;
  } catch (_) {
    return const {};
  }
}

List<int> _readPendingConfirms(OfflineRead read) {
  final prefs = read(sharedPreferencesProvider);
  final raw = prefs.getStringList(kArchiveConfirmPendingKey) ?? const [];
  final ids = <int>[];
  for (final value in raw) {
    final id = int.tryParse(value);
    if (id != null && id > 0 && !ids.contains(id)) ids.add(id);
  }
  return ids;
}

Future<void> _writePendingConfirms(OfflineRead read, Iterable<int> ids) =>
    read(sharedPreferencesProvider).setStringList(kArchiveConfirmPendingKey, [
      for (final id in ids) '$id',
    ]);

/// Records that an archived chapter finished downloading to this device and
/// flushes the small confirmation batch to the server (best effort).
Future<void> queueArchiveDownloadConfirmation(
  OfflineRead read,
  int chapterId, {
  bool Function()? isCurrent,
}) async {
  try {
    if (isCurrent?.call() == false) return;
    final archived = await loadArchivedChapterIds(read);
    if (archived.isEmpty || !archived.contains(chapterId)) return;
    final pending = _readPendingConfirms(read);
    if (!pending.contains(chapterId)) {
      pending.add(chapterId);
      await _writePendingConfirms(read, pending);
    }
    // Batch completions from a burst into one small confirm request.
    _confirmDebounce?.cancel();
    _confirmDebounce = Timer(_archiveConfirmDebounce, () {
      _confirmDebounce = null;
      unawaited(
        flushArchiveDownloadConfirmations(read, isCurrent: isCurrent),
      );
    });
  } catch (e) {
    logger.w('Offline: queue archive confirmation failed: $e');
  }
}

/// Sends pending archive download confirmations; keeps them for retry on
/// transient failures and drops them for servers without the endpoint.
Future<void> flushArchiveDownloadConfirmations(
  OfflineRead read, {
  bool Function()? isCurrent,
}) {
  final inFlight = _confirmFlush;
  if (inFlight != null) {
    _confirmFlushAgain = true;
    return inFlight;
  }
  final flight = _runConfirmFlush(read, isCurrent: isCurrent);
  _confirmFlush = flight;
  return flight.whenComplete(() {
    if (identical(_confirmFlush, flight)) _confirmFlush = null;
    if (_confirmFlushAgain) {
      _confirmFlushAgain = false;
      unawaited(flushArchiveDownloadConfirmations(read, isCurrent: isCurrent));
    }
  });
}

Future<void> _runConfirmFlush(
  OfflineRead read, {
  bool Function()? isCurrent,
}) async {
  try {
    while (isCurrent?.call() != false) {
      final pending = _readPendingConfirms(read);
      if (pending.isEmpty) return;
      final batch = pending.take(_archiveConfirmBatchSize).toList();
      final res = await http
          .post(
            Uri.parse('${_modBase(read)}/api/v1/mod/archive/confirm'),
            headers: _modHeaders(read),
            body: jsonEncode({'chapterIds': batch}),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        final remaining = _readPendingConfirms(read)
          ..removeWhere(batch.contains);
        await _writePendingConfirms(read, remaining);
      } else if (res.statusCode == 404 || res.statusCode == 405) {
        // Older server without explicit confirmation; the sync-list cleanup
        // fallback still reclaims restored copies later.
        await _writePendingConfirms(read, const []);
        return;
      } else {
        return;
      }
    }
  } catch (e) {
    logger.w('Offline: archive confirmation flush failed: $e');
  }
}
