// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: client API for the Suwayomi Server Mod REST endpoints.

import 'dart:convert';
import 'dart:math';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../constants/endpoints.dart';
import '../../../constants/enum.dart';
import '../../../global_providers/global_providers.dart';
import '../../auth/data/auth_credentials_store.dart';
import '../../auth/data/custom_headers_store.dart';
import '../../offline/data/keep_rule_sync.dart';
import '../../offline/data/offline_database.dart';
import '../../offline/data/offline_runtime_storage.dart';
import '../../offline/data/offline_types.dart';
import '../../settings/presentation/server/widget/client/server_port_tile/server_port_tile.dart';
import '../../settings/presentation/server/widget/client/server_url_tile/server_url_tile.dart';
import '../../settings/presentation/server/widget/credential_popup/credentials_popup.dart';
import '../presentation/backup/data/local_backup_service.dart';

const kModDeviceIdKey = 'mod_device_id';

Future<String> loadOrCreateModDeviceId(SharedPreferences prefs) async {
  final saved = prefs.getString(kModDeviceIdKey);
  if (saved != null && saved.length >= 8) return saved;
  final rng = Random.secure();
  final id = List.generate(16, (_) => rng.nextInt(16).toRadixString(16)).join();
  await prefs.setString(kModDeviceIdKey, id);
  return id;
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
    if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
    final decoded = jsonDecode(resp.body);
    return decoded is Map ? decoded.cast<String, Object?>() : null;
  } catch (_) {
    return null;
  }
}

Future<Map<String, Object?>?> _pushDeviceState({
  required String base,
  required Map<String, String> headers,
  required SharedPreferences prefs,
  required OfflineStorage? runtime,
}) async {
  if (runtime == null) return null;
  try {
    final deviceId = await loadOrCreateModDeviceId(prefs);
    final deviceName = await loadOrCreateDeviceName(prefs);
    final keepRules = await collectLocalKeepRulesForSync(prefs, runtime.db);
    final downloaded = await runtime.db.chaptersInState(
      OfflineDeviceState.downloaded,
    );
    final failed = await runtime.db.chaptersInState(OfflineDeviceState.error);
    var usedBytes = 0;
    for (final c in downloaded) {
      usedBytes += c.bytes.toInt();
    }
    return await _requestModJson(
      base: base,
      headers: headers,
      method: 'POST',
      path: '/devices/$deviceId/sync',
      body: {
        'name': deviceName,
        'downloadedChapterIds': [for (final c in downloaded) c.id],
        'failedChapterIds': [for (final c in failed) c.id],
        'storageUsedBytes': usedBytes,
        'chapterCount': downloaded.length,
        'keepRules': keepRules,
      },
    );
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
    );
    return result?['retryScheduled'] == true;
  } catch (_) {
    return false;
  }
}

// ---- ProviderContainer entry points (app startup) ----

Future<Map<String, Object?>?> syncModDeviceOnLaunch(
  ProviderContainer container,
) async {
  final response = await _pushDeviceState(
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
    runtime: container.read(offlineRuntimeStorageProvider),
  );
  if (response != null) {
    await applyMergedKeepRules(container, response);
  }
  return response;
}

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
Future<Map<String, Object?>?> syncModDeviceNow(WidgetRef ref) =>
    _pushDeviceState(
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
      runtime: ref.read(offlineRuntimeStorageProvider),
    );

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
);
