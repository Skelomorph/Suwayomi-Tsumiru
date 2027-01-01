// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: client API for the Suwayomi Server Mod REST endpoints.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../constants/endpoints.dart';
import '../../../constants/enum.dart';
import '../../../global_providers/global_providers.dart';
import '../../../utils/network/retry_after.dart';
import '../../about/presentation/about/controllers/about_controller.dart';
import '../../auth/data/auth_credentials_store.dart';
import '../../auth/data/custom_headers_store.dart';
import '../../offline/data/keep_rule_sync.dart';
import '../../offline/data/offline_database.dart';
import '../../offline/data/offline_download_progress.dart';
import '../../offline/data/offline_queue_limits.dart';
import '../../offline/data/offline_runtime_storage.dart';
import '../../offline/data/offline_storage_location.dart';
import '../../offline/data/offline_types.dart';
import '../../offline/data/server_download_budget.dart';
import '../../settings/presentation/server/widget/client/server_port_tile/server_port_tile.dart';
import '../../settings/presentation/server/widget/client/server_url_tile/server_url_tile.dart';
import '../../settings/presentation/server/widget/credential_popup/credentials_popup.dart';
import '../presentation/backup/data/local_backup_service.dart';
import 'mod_device_identity.dart';

export 'mod_device_identity.dart';

const kModSyncFrequencyKey = 'mod_sync_frequency_seconds';
const kModLastSyncMsKey = 'mod_last_sync_ms';
const kModServerCapabilitiesKey = 'mod_server_capabilities';
const kModServerCapsBaseKey = 'mod_server_caps_base';
const kModStateHashKeyPrefix = 'mod_state_hash_';
const kModRetryAfterAtMsKey = 'mod_sync_retry_after_at_ms';
const kModResyncBaseKey = 'mod_resync_base';
const kModResyncGenerationKey = 'mod_resync_generation';

const int kModSyncOff = -1;
const int kModSyncManual = 0;
const int kModSync30s = 30;
const int kModSync60s = 60;
const int kModSync5m = 300;
const int kDefaultModSyncSeconds = kModSync60s;

class ModServerInfo {
  const ModServerInfo({
    required this.version,
    required this.serverVersion,
    required this.apiVersion,
    required this.capabilities,
  });

  final String version;
  final String serverVersion;
  final int apiVersion;
  final List<String> capabilities;

  bool supports(String capability) => capabilities.contains(capability);

  static ModServerInfo? fromResponse(Map<String, Object?>? response) {
    final raw = response?['serverMod'];
    if (raw is! Map) return null;
    final caps = raw['capabilities'];
    return ModServerInfo(
      version: raw['version']?.toString() ?? 'unknown',
      serverVersion: raw['serverVersion']?.toString() ?? 'unknown',
      apiVersion: (raw['apiVersion'] as num?)?.toInt() ?? 1,
      capabilities: caps is List
          ? [for (final c in caps) c.toString()]
          : const [],
    );
  }
}

bool modServerSupportsKeepRules(Map<String, Object?>? response) {
  final info = ModServerInfo.fromResponse(response);
  if (info != null) return info.supports('keepRules');
  // Legacy server mods (before serverMod) may still return mergedKeepRules.
  return response?.containsKey('mergedKeepRules') == true;
}

String _serverBase({
  required String? baseUrl,
  required int? port,
  required bool addPort,
}) => Endpoints.baseApi(
  baseUrl: baseUrl,
  port: port,
  addPort: addPort,
  appendApiToUrl: false,
).replaceAll(RegExp(r'/+$'), '');

Map<String, String> _buildHeaders(
  AuthCredentialsState? creds,
  Map<String, String>? extra, {
  bool basicAuth = false,
  String? basicToken,
}) {
  final headers = <String, String>{'Content-Type': 'application/json'};
  if (basicAuth && basicToken != null && basicToken.isNotEmpty) {
    headers['Authorization'] = basicToken;
  }
  if (creds != null) {
    headers.addAll({
      ...?creds.uiAuthorizationHeader,
      ...?creds.simpleLoginCookieHeader,
    });
  }
  if (extra != null) applyCustomHeaders(headers, extra);
  return headers;
}

Future<Map<String, Object?>?> _requestModJson({
  required String base,
  required Map<String, String> headers,
  required String method,
  required String path,
  Map<String, Object?>? body,
  SharedPreferences? prefs,
}) async {
  if (base.isEmpty) return null;
  try {
    final uri = Uri.parse('$base/api/v1/mod$path');
    final resp =
        await (method == 'GET'
                ? http.get(uri, headers: headers)
                : http.post(
                    uri,
                    headers: headers,
                    body: jsonEncode(body ?? {}),
                  ))
            .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 429 || resp.statusCode == 503) {
      final delay =
          parseRetryAfterDuration(resp.headers['retry-after']) ??
          const Duration(seconds: 60);
      final retryAt = DateTime.now().add(delay).millisecondsSinceEpoch;
      if (prefs != null) {
        await prefs.setInt(kModRetryAfterAtMsKey, retryAt);
      }
      return null;
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
    if (prefs != null) {
      await prefs.remove(kModRetryAfterAtMsKey);
    }
    final decoded = jsonDecode(resp.body);
    return decoded is Map ? decoded.cast<String, Object?>() : null;
  } catch (_) {
    return null;
  }
}

/// Parses a server Retry-After value; exposed for tests.
Duration? parseModRetryAfter(String? header, {DateTime? now}) =>
    parseRetryAfterDuration(header, now: now);

String _stateHash({
  required List<int> downloaded,
  required List<int> failed,
  required List<Map<String, Object?>> keepRules,
}) => sha256
    .convert(
      utf8.encode(
        jsonEncode({
          'downloaded': downloaded,
          'failed': failed,
          'keepRules': keepRules,
        }),
      ),
    )
    .toString();

bool _serverHasCapability(
  SharedPreferences prefs,
  String base,
  String capability,
) =>
    prefs.getString(kModServerCapsBaseKey) == base &&
    (prefs.getStringList(kModServerCapabilitiesKey)?.contains(capability) ??
        false);

bool _serverHasDeltaSync(SharedPreferences prefs, String base) =>
    _serverHasCapability(prefs, base, 'deltaSync');

Future<void> _rememberServerResponse(
  SharedPreferences prefs,
  String base,
  String deviceId,
  String? sentStateHash,
  Map<String, Object?> response,
) async {
  final info = ModServerInfo.fromResponse(response);
  if (info != null) {
    await prefs.setString(kModServerCapsBaseKey, base);
    await prefs.setStringList(kModServerCapabilitiesKey, info.capabilities);
  } else {
    await prefs.remove(kModServerCapsBaseKey);
    await prefs.remove(kModServerCapabilitiesKey);
  }
  final rawLimits = response['clientLimits'];
  await saveClientDownloadLimits(
    prefs,
    rawLimits is Map
        ? {for (final e in rawLimits.entries) '${e.key}': e.value}
        : null,
  );
  if (sentStateHash != null) {
    final devices = response['devices'];
    String? serverHash;
    if (devices is List) {
      for (final raw in devices) {
        if (raw is Map && raw['deviceId']?.toString() == deviceId) {
          serverHash = raw['stateHash']?.toString();
          break;
        }
      }
    }
    if (serverHash == sentStateHash) {
      await prefs.setString('$kModStateHashKeyPrefix$deviceId', sentStateHash);
    } else {
      await prefs.remove('$kModStateHashKeyPrefix$deviceId');
    }
  }
  await prefs.setInt(kModLastSyncMsKey, DateTime.now().millisecondsSinceEpoch);
}

Future<({int? total, int? free})> _deviceStorageInfo() async {
  try {
    return await deviceStorageInfo();
  } catch (_) {
    return (total: null, free: null);
  }
}

Future<Map<String, Object?>?> _pushDeviceState({
  required String base,
  required Map<String, String> headers,
  required SharedPreferences prefs,
  required OfflineStorage? runtime,
  required String clientVersion,
  Map<int, ChapterDownloadProgress>? progress,
  int? storageTotalBytes,
  int? storageFreeBytes,
  bool forceFull = false,
}) async {
  if (runtime == null) return null;
  try {
    final deviceId = await loadOrCreateModDeviceId(prefs);
    final deviceName = await loadOrCreateDeviceName(prefs);
    final keepRulesRaw = await collectLocalKeepRulesForSync(prefs, runtime.db);
    final supportsRuleRevisions = _serverHasCapability(
      prefs,
      base,
      'keepRuleRevisions',
    );
    final keepRules = supportsRuleRevisions
        ? keepRulesRaw
        : [
            for (final rule in keepRulesRaw) {...rule}..remove('revision'),
          ];
    final downloadedRows = await runtime.db.chaptersInState(
      OfflineDeviceState.downloaded,
    );
    final failedRows = await runtime.db.chaptersInState(
      OfflineDeviceState.error,
    );
    final queuedRows = await runtime.db.chaptersInState(
      OfflineDeviceState.queued,
    );
    final downloadingRows = await runtime.db.chaptersInState(
      OfflineDeviceState.downloading,
    );
    final downloadedIds = [for (final c in downloadedRows) c.id]..sort();
    final failedIds = [for (final c in failedRows) c.id]..sort();
    final queuedIds = [for (final c in queuedRows) c.id]..sort();
    final downloadingIds = [for (final c in downloadingRows) c.id]..sort();
    var usedBytes = 0;
    for (final c in downloadedRows) {
      usedBytes += c.bytes.toInt();
    }
    final lastError = failedRows.isEmpty
        ? null
        : failedRows.first.failureReason?.trim();
    final stateHash = _stateHash(
      downloaded: downloadedIds,
      failed: failedIds,
      keepRules: keepRulesRaw,
    );
    final lastHash = prefs.getString('$kModStateHashKeyPrefix$deviceId');
    final canHeartbeat =
        !forceFull &&
        _serverHasDeltaSync(prefs, base) &&
        lastHash == stateHash;
    final active = downloadingRows.isNotEmpty
        ? downloadingRows.first
        : (queuedRows.isNotEmpty ? queuedRows.first : null);
    double? currentProgress;
    if (active != null && progress != null) {
      final p = progress[active.id];
      if (p != null && p.total > 0) {
        currentProgress = (p.done / p.total).clamp(0.0, 1.0);
      }
    }
    final payload = <String, Object?>{
      'name': deviceName,
      'stateHash': stateHash,
      'clientVersion': clientVersion,
      'keepRules': keepRules,
      if (!canHeartbeat) ...{
        'downloadedChapterIds': downloadedIds,
        'failedChapterIds': failedIds,
      },
      'queuedChapterIds': queuedIds,
      'downloadingChapterIds': downloadingIds,
      if (active != null) ...{
        'currentChapterId': active.id,
        'currentChapterName': active.name,
        'currentProgress': ?currentProgress,
      },
      'storageUsedBytes': usedBytes,
      'storageTotalBytes': ?storageTotalBytes,
      'storageFreeBytes': ?storageFreeBytes,
      'chapterCount': downloadedRows.length,
      'lastError': ?lastError,
    };
    final requestHeaders = {
      ...headers,
      'X-Tsumiru-Device-Id': deviceId,
      'X-Tsumiru-Device-Name': deviceName,
    };
    final response = await _requestModJson(
      base: base,
      headers: requestHeaders,
      method: 'POST',
      path: '/devices/$deviceId/sync',
      body: payload,
      prefs: prefs,
    );
    if (response != null) {
      await _rememberServerResponse(prefs, base, deviceId, stateHash, response);
    }
    return response;
  } catch (_) {
    // Server mod endpoints are optional; older servers simply do not answer.
    return null;
  }
}

Future<bool> _reportFailure({
  required String base,
  required Map<String, String> headers,
  required SharedPreferences prefs,
  required int? mangaId,
  required int? chapterId,
  required String kind,
  required String message,
  required bool retry,
}) async {
  try {
    final deviceId = await loadOrCreateModDeviceId(prefs);
    final result = await _requestModJson(
      base: base,
      headers: headers,
      method: 'POST',
      path: '/report',
      body: {
        'deviceId': deviceId,
        'mangaId': mangaId,
        'chapterId': chapterId,
        'kind': kind,
        'message': message,
        'retry': retry,
      },
      prefs: prefs,
    );
    return result?['retryScheduled'] == true;
  } catch (_) {
    return false;
  }
}

// ---- ProviderContainer entry points (app startup / periodic sync) ----

/// Server admin forced-resync: when the server's generation is newer than the
/// last one seen for this server base, clear the client enqueue dedupe cache
/// and run a full keep-rule/queue reconcile. Returns true when handled.
Future<bool> _handleForceResync({
  required ProviderContainer container,
  required SharedPreferences prefs,
  required String base,
  required Map<String, Object?> response,
}) async {
  final raw = response['resyncGeneration'];
  final generation = raw is num
      ? raw.toInt()
      : int.tryParse('${raw ?? ''}') ?? 0;
  final previousBase = prefs.getString(kModResyncBaseKey);
  final previousGeneration = prefs.getInt(kModResyncGenerationKey) ?? 0;
  if (previousBase != base) {
    await prefs.setString(kModResyncBaseKey, base);
    await prefs.setInt(kModResyncGenerationKey, generation);
    return false;
  }
  if (generation <= previousGeneration) {
    if (generation != previousGeneration) {
      await prefs.setInt(kModResyncGenerationKey, generation);
    }
    return false;
  }
  await prefs.remove(kServerEnqueuePendingKey);
  try {
    await applyMergedKeepRules(container, response, force: true);
  } catch (_) {
    // Keep the generation update in finally so one bad pass does not loop.
  } finally {
    await prefs.setInt(kModResyncGenerationKey, generation);
  }
  return true;
}

Future<Map<String, Object?>?> syncModDeviceForContainer(
  ProviderContainer container, {
  bool allowWhenOff = false,
}) async {
  final prefs = container.read(sharedPreferencesProvider);
  final frequency =
      prefs.getInt(kModSyncFrequencyKey) ?? kDefaultModSyncSeconds;
  if (!allowWhenOff && frequency == kModSyncOff) return null;
  Map<int, ChapterDownloadProgress>? progress;
  try {
    progress = container.read(offlineDownloadProgressProvider);
  } catch (_) {}
  final storage = await _deviceStorageInfo();
  final base = _serverBase(
    baseUrl: container.read(serverUrlProvider),
    port: container.read(serverPortProvider),
    addPort: container.read(serverPortToggleProvider) ?? false,
  );
  final headers = _buildHeaders(
    container.read(authCredentialsStoreProvider).value,
    container.read(customHttpHeadersProvider).value,
    basicAuth: container.read(authTypeKeyProvider) == AuthType.basic,
    basicToken: container.read(credentialsProvider).value,
  );
  final runtime = container.read(offlineRuntimeStorageProvider);
  final clientVersion = container.read(packageInfoProvider).version;
  final response = await _pushDeviceState(
    base: base,
    headers: headers,
    prefs: prefs,
    runtime: runtime,
    clientVersion: clientVersion,
    progress: progress,
    storageTotalBytes: storage.total,
    storageFreeBytes: storage.free,
  );
  if (response != null) {
    final forced = await _handleForceResync(
      container: container,
      prefs: prefs,
      base: base,
      response: response,
    );
    if (forced) {
      await _pushDeviceState(
        base: base,
        headers: headers,
        prefs: prefs,
        runtime: runtime,
        clientVersion: clientVersion,
        progress: progress,
        storageTotalBytes: storage.total,
        storageFreeBytes: storage.free,
        forceFull: true,
      );
    } else {
      await applyMergedKeepRules(container, response);
    }
  }
  return response;
}

Future<Map<String, Object?>?> syncModDeviceOnLaunch(
  ProviderContainer container,
) => syncModDeviceForContainer(container);

Future<bool> reportModFailure(
  ProviderContainer container, {
  required int? mangaId,
  required int? chapterId,
  String kind = 'download',
  String message = '',
  bool retry = true,
}) => _reportFailure(
  base: _serverBase(
    baseUrl: container.read(serverUrlProvider),
    port: container.read(serverPortProvider),
    addPort: container.read(serverPortToggleProvider) ?? false,
  ),
  headers: _buildHeaders(
    container.read(authCredentialsStoreProvider).value,
    container.read(customHttpHeadersProvider).value,
    basicAuth: container.read(authTypeKeyProvider) == AuthType.basic,
    basicToken: container.read(credentialsProvider).value,
  ),
  prefs: container.read(sharedPreferencesProvider),
  mangaId: mangaId,
  chapterId: chapterId,
  kind: kind,
  message: message,
  retry: retry,
);

// ---- Ref entry points (background downloader) ----

Future<bool> reportModFailureFromRef(
  Ref ref, {
  required int? mangaId,
  required int? chapterId,
  String kind = 'download',
  String message = '',
  bool retry = true,
}) => _reportFailure(
  base: _serverBase(
    baseUrl: ref.read(serverUrlProvider),
    port: ref.read(serverPortProvider),
    addPort: ref.read(serverPortToggleProvider) ?? false,
  ),
  headers: _buildHeaders(
    ref.read(authCredentialsStoreProvider).value,
    ref.read(customHttpHeadersProvider).value,
    basicAuth: ref.read(authTypeKeyProvider) == AuthType.basic,
    basicToken: ref.read(credentialsProvider).value,
  ),
  prefs: ref.read(sharedPreferencesProvider),
  mangaId: mangaId,
  chapterId: chapterId,
  kind: kind,
  message: message,
  retry: retry,
);

// ---- WidgetRef entry points (Devices & sync screen) ----

/// User-triggered sync from the Devices & sync screen; returns null if unavailable.
Future<Map<String, Object?>?> syncModDeviceNow(WidgetRef ref) async {
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final prefs = ref.read(sharedPreferencesProvider);
  Map<int, ChapterDownloadProgress>? progress;
  try {
    progress = ref.read(offlineDownloadProgressProvider);
  } catch (_) {}
  final storage = await _deviceStorageInfo();
  final base = _serverBase(
    baseUrl: ref.read(serverUrlProvider),
    port: ref.read(serverPortProvider),
    addPort: ref.read(serverPortToggleProvider) ?? false,
  );
  final headers = _buildHeaders(
    ref.read(authCredentialsStoreProvider).value,
    ref.read(customHttpHeadersProvider).value,
    basicAuth: ref.read(authTypeKeyProvider) == AuthType.basic,
    basicToken: ref.read(credentialsProvider).value,
  );
  final runtime = ref.read(offlineRuntimeStorageProvider);
  final clientVersion = ref.read(packageInfoProvider).version;
  final response = await _pushDeviceState(
    base: base,
    headers: headers,
    prefs: prefs,
    runtime: runtime,
    clientVersion: clientVersion,
    progress: progress,
    storageTotalBytes: storage.total,
    storageFreeBytes: storage.free,
  );
  if (response != null) {
    final forced = await _handleForceResync(
      container: container,
      prefs: prefs,
      base: base,
      response: response,
    );
    if (forced) {
      await _pushDeviceState(
        base: base,
        headers: headers,
        prefs: prefs,
        runtime: runtime,
        clientVersion: clientVersion,
        progress: progress,
        storageTotalBytes: storage.total,
        storageFreeBytes: storage.free,
        forceFull: true,
      );
    }
  }
  return response;
}

/// Fetch known devices + merged chapter state from the server mod API.
Future<Map<String, Object?>?> fetchModDevices(WidgetRef ref) => _requestModJson(
  base: _serverBase(
    baseUrl: ref.read(serverUrlProvider),
    port: ref.read(serverPortProvider),
    addPort: ref.read(serverPortToggleProvider) ?? false,
  ),
  headers: _buildHeaders(
    ref.read(authCredentialsStoreProvider).value,
    ref.read(customHttpHeadersProvider).value,
    basicAuth: ref.read(authTypeKeyProvider) == AuthType.basic,
    basicToken: ref.read(credentialsProvider).value,
  ),
  method: 'GET',
  path: '/devices',
  prefs: ref.read(sharedPreferencesProvider),
);

/// Fetch archive availability/index status from the server mod API.
Future<Map<String, Object?>?> fetchModArchiveStatus(Ref ref) => _requestModJson(
  base: _serverBase(
    baseUrl: ref.read(serverUrlProvider),
    port: ref.read(serverPortProvider),
    addPort: ref.read(serverPortToggleProvider) ?? false,
  ),
  headers: _buildHeaders(
    ref.read(authCredentialsStoreProvider).value,
    ref.read(customHttpHeadersProvider).value,
    basicAuth: ref.read(authTypeKeyProvider) == AuthType.basic,
    basicToken: ref.read(credentialsProvider).value,
  ),
  method: 'GET',
  path: '/archive/status',
  prefs: ref.read(sharedPreferencesProvider),
);

/// Archive status returned by `GET /api/v1/mod/archive/status`.
class ModArchiveStatus {
  const ModArchiveStatus({
    required this.enabled,
    required this.available,
    this.reason,
    this.checkedAt,
    this.stale = false,
    this.indexAvailable = false,
    this.indexedChapters,
    this.fallbackBlocked = false,
  });

  final bool enabled;
  final bool available;
  final String? reason;
  final int? checkedAt;
  final bool stale;
  final bool indexAvailable;
  final int? indexedChapters;
  final bool fallbackBlocked;

  /// Warning is only shown when the server confirms the archive is unavailable and
  /// archived chapters are waiting instead of falling back to sources.
  bool get showWarning => enabled && fallbackBlocked;

  static ModArchiveStatus? fromResponse(Map<String, Object?>? response) {
    if (response == null) return null;
    final available = response['available'];
    if (available is! bool) return null;
    final reason = response['reason']?.toString().trim();
    return ModArchiveStatus(
      enabled: response['enabled'] == true,
      available: available,
      reason: reason == null || reason.isEmpty ? null : reason,
      checkedAt: (response['checkedAt'] as num?)?.toInt(),
      stale: response['stale'] == true,
      indexAvailable: response['indexAvailable'] == true,
      indexedChapters: (response['indexedChapters'] as num?)?.toInt(),
      fallbackBlocked: response['fallbackBlocked'] == true,
    );
  }
}

/// Fetch known devices + compatibility info from a container (periodic UI refresh).
Future<Map<String, Object?>?> fetchModDevicesForContainer(
  ProviderContainer container,
) => _requestModJson(
  base: _serverBase(
    baseUrl: container.read(serverUrlProvider),
    port: container.read(serverPortProvider),
    addPort: container.read(serverPortToggleProvider) ?? false,
  ),
  headers: _buildHeaders(
    container.read(authCredentialsStoreProvider).value,
    container.read(customHttpHeadersProvider).value,
    basicAuth: container.read(authTypeKeyProvider) == AuthType.basic,
    basicToken: container.read(credentialsProvider).value,
  ),
  method: 'GET',
  path: '/devices',
  prefs: container.read(sharedPreferencesProvider),
);

/// Rename a device record on the server mod API.
Future<Map<String, Object?>?> renameModDevice(
  ProviderContainer container,
  String deviceId,
  String name,
) async {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return null;
  return _requestModJson(
    base: _serverBase(
      baseUrl: container.read(serverUrlProvider),
      port: container.read(serverPortProvider),
      addPort: container.read(serverPortToggleProvider) ?? false,
    ),
    headers: _buildHeaders(
      container.read(authCredentialsStoreProvider).value,
      container.read(customHttpHeadersProvider).value,
      basicAuth: container.read(authTypeKeyProvider) == AuthType.basic,
      basicToken: container.read(credentialsProvider).value,
    ),
    method: 'POST',
    path: '/devices/${Uri.encodeComponent(deviceId)}/rename',
    body: {'name': trimmed},
    prefs: container.read(sharedPreferencesProvider),
  );
}

/// Remove a device record from the server mod state.
Future<Map<String, Object?>?> deleteModDevice(
  ProviderContainer container,
  String deviceId,
) async {
  final base = _serverBase(
    baseUrl: container.read(serverUrlProvider),
    port: container.read(serverPortProvider),
    addPort: container.read(serverPortToggleProvider) ?? false,
  );
  if (base.isEmpty) return null;
  try {
    final uri = Uri.parse(
      '$base/api/v1/mod/devices/${Uri.encodeComponent(deviceId)}',
    );
    final resp = await http
        .delete(
          uri,
          headers: _buildHeaders(
            container.read(authCredentialsStoreProvider).value,
            container.read(customHttpHeadersProvider).value,
            basicAuth: container.read(authTypeKeyProvider) == AuthType.basic,
            basicToken: container.read(credentialsProvider).value,
          ),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
    final decoded = jsonDecode(resp.body);
    return decoded is Map ? decoded.cast<String, Object?>() : null;
  } catch (_) {
    return null;
  }
}

/// Detailed parked/paused source diagnostics for server troubleshooting.
Future<List<Map<String, Object?>>?> fetchModSourceStates(WidgetRef ref) async {
  final base = _serverBase(
    baseUrl: ref.read(serverUrlProvider),
    port: ref.read(serverPortProvider),
    addPort: ref.read(serverPortToggleProvider) ?? false,
  );
  if (base.isEmpty) return null;
  try {
    final uri = Uri.parse('$base/api/v1/mod/sources');
    final resp = await http
        .get(
          uri,
          headers: _buildHeaders(
            ref.read(authCredentialsStoreProvider).value,
            ref.read(customHttpHeadersProvider).value,
            basicAuth: ref.read(authTypeKeyProvider) == AuthType.basic,
            basicToken: ref.read(credentialsProvider).value,
          ),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
    final decoded = jsonDecode(resp.body);
    if (decoded is! List) return null;
    return [
      for (final item in decoded)
        if (item is Map) item.cast<String, Object?>(),
    ];
  } catch (_) {
    return null;
  }
}

/// Clear a source park (retry) or skip its failing chapter then clear the park.
Future<bool> retryModSource(
  WidgetRef ref,
  String sourceId, {
  bool skipFailing = false,
}) async {
  final res = await _requestModJson(
    base: _serverBase(
      baseUrl: ref.read(serverUrlProvider),
      port: ref.read(serverPortProvider),
      addPort: ref.read(serverPortToggleProvider) ?? false,
    ),
    headers: _buildHeaders(
      ref.read(authCredentialsStoreProvider).value,
      ref.read(customHttpHeadersProvider).value,
      basicAuth: ref.read(authTypeKeyProvider) == AuthType.basic,
      basicToken: ref.read(credentialsProvider).value,
    ),
    method: 'POST',
    path: '/sources/${Uri.encodeComponent(sourceId)}/${skipFailing ? 'skip' : 'retry'}',
    body: const {},
    prefs: ref.read(sharedPreferencesProvider),
  );
  return res?['ok'] == true;
}