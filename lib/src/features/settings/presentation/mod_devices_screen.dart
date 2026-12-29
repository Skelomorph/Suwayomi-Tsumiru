// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: devices & sync screen backed by the Suwayomi Server Mod API.

import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../offline/data/keep_rule_sync.dart';
import '../../offline/data/mod_download_power.dart';
import '../../offline/data/offline_database.dart';
import '../../offline/data/offline_download_providers.dart';
import '../../offline/data/offline_runtime_storage.dart';
import '../../offline/data/offline_settings_providers.dart';
import '../../offline/presentation/offline_settings_format.dart';
import '../data/cross_device_downloads.dart';
import '../data/mod_server_api.dart';
import '../data/mod_sync_scheduler.dart';
import 'backup/data/local_backup_service.dart';

class ModDevicesScreen extends ConsumerStatefulWidget {
  const ModDevicesScreen({super.key});

  @override
  ConsumerState<ModDevicesScreen> createState() => _ModDevicesScreenState();
}

class _ModDevicesScreenState extends ConsumerState<ModDevicesScreen> {
  Map<String, Object?>? _data;
  bool _loading = true;
  bool _syncing = false;
  Timer? _refreshTimer;
  int _frequency = kDefaultModSyncSeconds;
  int? _lastSentMs;
  String? _localDeviceId;
  String _localDeviceName = '';
  String _deviceFilter = 'all';
  String _deviceQuery = '';
  int? _seriesFilter;
  List<({int id, String title})> _seriesOptions = const [];
  Map<int, int> _chapterMangaIds = const {};

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _frequency = prefs.getInt(kModSyncFrequencyKey) ?? kDefaultModSyncSeconds;
    _lastSentMs = prefs.getInt(kModLastSyncMsKey);
    _loadLocalDevice(prefs);
    _scheduleAutoRefresh();
    _refresh();
  }

  Future<void> _loadLocalDevice(SharedPreferences prefs) async {
    final id = await loadOrCreateModDeviceId(prefs);
    final name = await loadOrCreateDeviceName(prefs);
    if (!mounted) return;
    setState(() {
      _localDeviceId = id;
      _localDeviceName = name;
    });
  }

  Future<void> _loadSeriesOptions() async {
    final runtime = ref.read(offlineRuntimeStorageProvider);
    if (runtime == null) return;
    try {
      final rows = await runtime.db.select(runtime.db.offlineChapters).get();
      final chapterMap = <int, int>{
        for (final row in rows)
          if (row.mangaId > 0) row.id: row.mangaId,
      };
      final mangaIds = {
        for (final row in rows)
          if (row.mangaId > 0 &&
              (row.deviceState == OfflineDeviceState.downloaded ||
                  row.deviceState == OfflineDeviceState.queued ||
                  row.deviceState == OfflineDeviceState.downloading ||
                  row.deviceState == OfflineDeviceState.error))
            row.mangaId,
      };
      final mangas = await runtime.db.libraryManga();
      final options = [
        for (final m in mangas)
          if (mangaIds.contains(m.id)) (id: m.id, title: m.title),
      ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _chapterMangaIds = chapterMap;
        _seriesOptions = options;
        if (_seriesFilter != null &&
            !options.any((o) => o.id == _seriesFilter)) {
          _seriesFilter = null;
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _scheduleAutoRefresh() {
    _refreshTimer?.cancel();
    if (_frequency <= kModSyncManual) return;
    _refreshTimer = Timer.periodic(
      Duration(seconds: _frequency),
      (_) => _refresh(silent: true),
    );
  }

  Future<void> _refresh({bool silent = false}) async {
    if (mounted && !silent) {
      setState(() => _loading = true);
    }
    final result = await fetchModDevices(ref);
    if (!mounted) return;
    if (result != null) {
      unawaited(
        applyMergedKeepRules(
          ProviderScope.containerOf(context, listen: false),
          result,
        ),
      );
    }
    setState(() {
      _data = result;
      _loading = false;
      _lastSentMs = ref
          .read(sharedPreferencesProvider)
          .getInt(kModLastSyncMsKey);
    });
    unawaited(_loadSeriesOptions());
  }

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final result = await syncModDeviceNow(ref);
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _lastSentMs = ref
          .read(sharedPreferencesProvider)
          .getInt(kModLastSyncMsKey);
    });
    if (result != null) {
      setState(() => _data = result);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.modDevicesSynced)));
      }
      final prefs = ref.read(sharedPreferencesProvider);
      final container = ProviderScope.containerOf(context, listen: false);
      await applyMergedKeepRules(container, result);
      if (!mounted) return;
      if (prefs.getBool(kCrossDeviceAutoDownloadKey) == true) {
        await downloadCrossDeviceMissing(
          container,
          syncResponse: result,
          context: context,
        );
      }
    } else {
      await _refresh();
    }
  }

  Future<void> _downloadMissing() async {
    final data = _data ?? await fetchModDevices(ref);
    if (!mounted) return;
    final count = await downloadCrossDeviceMissing(
      ProviderScope.containerOf(context, listen: false),
      syncResponse: data,
      context: context,
      includeErrors: true,
    );
    if (!mounted) return;
    setState(() => _data = data);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? context.l10n.modCrossDeviceQueued(count)
              : context.l10n.modCrossDeviceNone,
        ),
      ),
    );
  }

  Future<void> _setFrequency(int value) async {
    await ref
        .read(sharedPreferencesProvider)
        .setInt(kModSyncFrequencyKey, value);
    if (!mounted) return;
    setState(() => _frequency = value);
    _scheduleAutoRefresh();
    activeModSyncScheduler?.reschedule();
  }

  Future<void> _removeDevice(String deviceId) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.modSyncRemoveDeviceTitle),
        content: Text(l10n.modSyncRemoveDeviceBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final result = await deleteModDevice(container, deviceId);
    if (!mounted) return;
    if (result != null) setState(() => _data = result);
  }

  Future<void> _renameDevice(Map<dynamic, dynamic> device) async {
    final id = device['deviceId']?.toString();
    if (id == null || id.isEmpty) return;
    final isLocal = id == _localDeviceId;
    final l10n = context.l10n;
    final controller = TextEditingController(
      text: device['name']?.toString() ?? '',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.modDevicesRenameTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 100,
          decoration: InputDecoration(hintText: l10n.modDevicesRenameHint),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted) return;
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty) return;
    if (isLocal) {
      await ref
          .read(sharedPreferencesProvider)
          .setString(kModDeviceNameKey, trimmed);
      if (!mounted) return;
      setState(() => _localDeviceName = trimmed);
      await _syncNow();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.modDevicesRenamed)));
      }
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final result = await renameModDevice(container, id, trimmed);
    if (!mounted) return;
    if (result != null) {
      setState(() => _data = result);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.modDevicesRenamed)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.modDevicesRenameFailed)),
      );
    }
  }

  Future<void> _retryFailedOnThisDevice() async {
    final l10n = context.l10n;
    final count = await retryAllFailedChapters(ref);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? l10n.modDevicesRetryFailedCount(count)
              : l10n.modDevicesRetryFailedNone,
        ),
      ),
    );
    if (count > 0) await _syncNow();
  }

  bool _deviceMatchesFilters(Map d) {
    final online = d['online'] == true;
    if (_deviceFilter == 'online' && !online) return false;
    if (_deviceFilter == 'offline' && online) return false;
    final name = (d['name']?.toString() ?? '').toLowerCase();
    if (_deviceQuery.isNotEmpty && !name.contains(_deviceQuery.toLowerCase())) {
      return false;
    }
    final seriesId = _seriesFilter;
    if (seriesId != null) {
      final contains =
          [
            'downloadedChapterIds',
            'failedChapterIds',
            'queuedChapterIds',
            'downloadingChapterIds',
          ].any((key) {
            final list = d[key];
            return list is List &&
                list.any(
                  (id) => id is num && _chapterMangaIds[id.toInt()] == seriesId,
                );
          });
      if (!contains) return false;
    }
    return true;
  }

  ({int downloaded, int failed}) _seriesCountsForDevice(Map d, int seriesId) {
    int count(String key) {
      final list = d[key];
      if (list is! List) return 0;
      return list
          .where((id) => id is num && _chapterMangaIds[id.toInt()] == seriesId)
          .length;
    }

    return (
      downloaded: count('downloadedChapterIds'),
      failed: count('failedChapterIds'),
    );
  }

  int _countList(Map<String, Object?> data, String key) {
    final list = data[key];
    return list is List ? list.length : 0;
  }

  int _countDeviceList(Map d, String key) {
    final list = d[key];
    return list is List ? list.length : 0;
  }

  String _frequencyLabel(int seconds, AppLocalizations l10n) =>
      switch (seconds) {
        kModSyncOff => l10n.modSyncFrequencyOff,
        kModSyncManual => l10n.modSyncFrequencyManual,
        kModSync30s => l10n.modSyncFrequency30,
        kModSync60s => l10n.modSyncFrequency60,
        kModSync5m => l10n.modSyncFrequency300,
        _ => l10n.modSyncFrequency60,
      };

  String _formatLastSent(int? ms, AppLocalizations l10n) {
    if (ms == null) return l10n.modSyncNever;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} $hh:$mm:$ss';
  }

  String? _compatibilityText(
    Map<String, Object?>? data,
    AppLocalizations l10n,
  ) {
    if (data == null) return null;
    final info = ModServerInfo.fromResponse(data);
    if (info == null) return l10n.modSyncLegacyServer;
    final features = <String>[
      if (info.supports('keepRules')) l10n.modSyncCompatibilityKeepRules,
    ];
    return 'Server mod ${info.version} (${info.serverVersion}) · API ${info.apiVersion}'
        '${features.isEmpty ? '' : ' · ${features.join(', ')}'}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final data = _data;
    final allDevices = (data?['devices'] as List?)?.cast<Map>() ?? const [];
    final devices = allDevices.where(_deviceMatchesFilters).toList();
    final compatibility = _compatibilityText(data, l10n);
    final message = data != null && compatibility == null
        ? null
        : (data != null ? compatibility : l10n.modDevicesUnavailable);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.modDevicesTitle),
        actions: [
          IconButton(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: l10n.modDevicesRefresh,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.sync),
                          title: Text(l10n.modDevicesSyncNow),
                          subtitle: Text(
                            _syncing
                                ? l10n.modDevicesSyncProgress
                                : l10n.modDevicesSubtitle,
                          ),
                          trailing: _syncing
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.chevron_right),
                          onTap: _syncing ? null : _syncNow,
                        ),
                        if (_syncing)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: LinearProgressIndicator(),
                          ),
                        ListTile(
                          leading: const Icon(Icons.schedule),
                          title: Text(l10n.modSyncFrequencyTitle),
                          subtitle: Text(l10n.modSyncFrequencySubtitle),
                          trailing: DropdownButton<int>(
                            value: _frequency,
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final value in const [
                                kModSyncOff,
                                kModSyncManual,
                                kModSync30s,
                                kModSync60s,
                                kModSync5m,
                              ])
                                DropdownMenuItem<int>(
                                  value: value,
                                  child: Text(_frequencyLabel(value, l10n)),
                                ),
                            ],
                            onChanged: _syncing
                                ? null
                                : (value) {
                                    if (value != null) _setFrequency(value);
                                  },
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.history),
                          title: Text(l10n.modSyncLastSent),
                          subtitle: Text(
                            '${_formatLastSent(_lastSentMs, l10n)} · '
                            '${_frequencyLabel(_frequency, l10n)}',
                          ),
                        ),
                        if (message != null)
                          ListTile(
                            leading: const Icon(Icons.verified_outlined),
                            title: Text(l10n.modSyncCompatibility),
                            subtitle: Text(message),
                          ),
                        SwitchListTile(
                          secondary: const Icon(Icons.wifi),
                          title: Text(l10n.downloadOverWifiOnly),
                          value: ref.watch(offlineWifiOnlyProvider) ?? true,
                          onChanged: (v) async {
                            ref
                                .read(offlineWifiOnlyProvider.notifier)
                                .update(v);
                          },
                        ),
                        SwitchListTile(
                          secondary: const Icon(Icons.sync_alt),
                          title: Text(l10n.modSyncWifiOnlyTitle),
                          subtitle: Text(l10n.modSyncWifiOnlySubtitle),
                          value: ref.watch(modSyncWifiOnlyProvider),
                          onChanged: (v) async {
                            await ref
                                .read(modSyncWifiOnlyProvider.notifier)
                                .set(v);
                          },
                        ),
                        SwitchListTile(
                          secondary: const Icon(Icons.battery_charging_full),
                          title: Text(l10n.modChargingOnlyTitle),
                          subtitle: Text(l10n.modChargingOnlySubtitle),
                          value: ref.watch(modChargingOnlyProvider),
                          onChanged: (v) async {
                            await ref
                                .read(modChargingOnlyProvider.notifier)
                                .set(v);
                          },
                        ),
                        SwitchListTile(
                          secondary: const Icon(Icons.battery_saver),
                          title: Text(l10n.modBatterySaverPauseTitle),
                          subtitle: Text(l10n.modBatterySaverPauseSubtitle),
                          value: ref.watch(modBatterySaverPauseProvider),
                          onChanged: (v) async {
                            await ref
                                .read(modBatterySaverPauseProvider.notifier)
                                .set(v);
                          },
                        ),
                        SwitchListTile(
                          secondary: const Icon(Icons.download_for_offline),
                          title: Text(l10n.modCrossDeviceAutoTitle),
                          subtitle: Text(l10n.modCrossDeviceAutoSubtitle),
                          value:
                              ref
                                  .watch(sharedPreferencesProvider)
                                  .getBool(kCrossDeviceAutoDownloadKey) ==
                              true,
                          onChanged: (v) async {
                            await ref
                                .read(sharedPreferencesProvider)
                                .setBool(kCrossDeviceAutoDownloadKey, v);
                            if (mounted) setState(() {});
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.cloud_download),
                          title: Text(l10n.modCrossDeviceDownloadNow),
                          subtitle: Text(
                            l10n.modCrossDeviceDownloadNowSubtitle,
                          ),
                          onTap: _syncing ? null : _downloadMissing,
                        ),
                      ],
                    ),
                  ),
                  if (data == null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        l10n.modDevicesUnavailable,
                        textAlign: TextAlign.center,
                      ),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                      child: Text(
                        '${l10n.modDevicesMergedDownloaded}: '
                        '${_countList(data, 'mergedDownloadedChapterIds')}'
                        '  ·  ${l10n.modDevicesMergedFailed}: '
                        '${_countList(data, 'mergedFailedChapterIds')}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final entry in [
                            ('all', l10n.modDevicesFilterAll),
                            ('online', l10n.modDevicesFilterOnline),
                            ('offline', l10n.modDevicesFilterOffline),
                          ])
                            ChoiceChip(
                              label: Text(entry.$2),
                              selected: _deviceFilter == entry.$1,
                              onSelected: (_) =>
                                  setState(() => _deviceFilter = entry.$1),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                      child: TextField(
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search),
                          hintText: l10n.modDevicesFilterDevicesHint,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (value) =>
                            setState(() => _deviceQuery = value.trim()),
                      ),
                    ),
                    if (_seriesOptions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                l10n.modDevicesSeriesFilter,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                            DropdownButton<int?>(
                              value: _seriesFilter,
                              underline: const SizedBox.shrink(),
                              items: [
                                DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text(l10n.modDevicesAllSeries),
                                ),
                                for (final option in _seriesOptions)
                                  DropdownMenuItem<int?>(
                                    value: option.id,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 190,
                                      ),
                                      child: Text(
                                        option.title,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                              ],
                              onChanged: (value) =>
                                  setState(() => _seriesFilter = value),
                            ),
                          ],
                        ),
                      ),
                    if (_localDeviceName.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'This device: $_localDeviceName',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _syncing
                                  ? null
                                  : _retryFailedOnThisDevice,
                              icon: const Icon(Icons.refresh, size: 18),
                              label: Text(l10n.modDevicesRetryFailed),
                            ),
                          ],
                        ),
                      ),
                    if (devices.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          allDevices.isEmpty
                              ? l10n.modDevicesEmpty
                              : l10n.modDevicesNoMatch,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    for (final d in devices)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.devices),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  d['name']?.toString() ?? 'Device',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                d['online'] == true
                                    ? l10n.modSyncOnline
                                    : l10n.modSyncOffline,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: d['online'] == true
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.primary
                                          : Theme.of(
                                              context,
                                            ).colorScheme.outline,
                                    ),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            [
                              '${l10n.modDevicesDownloadedLabel}: '
                                  '${_countDeviceList(d, 'downloadedChapterIds')}',
                              '${l10n.modDevicesFailedLabel}: '
                                  '${_countDeviceList(d, 'failedChapterIds')}'
                                  ' · ${l10n.modSyncQueuedLabel}: '
                                  '${_countDeviceList(d, 'queuedChapterIds')}'
                                  ' · ${l10n.modSyncDownloadingLabel}: '
                                  '${_countDeviceList(d, 'downloadingChapterIds')}',
                              if (d['currentChapterName'] != null)
                                '${l10n.modSyncCurrent}: ${d['currentChapterName']}'
                                    '${d['currentProgress'] is num ? ' (${((d['currentProgress'] as num) * 100).round()}%)' : ''}',
                              if (d['storageUsedBytes'] is num)
                                '${l10n.modDevicesStorageUsed}: '
                                    '${formatBytes((d['storageUsedBytes'] as num).toInt())}'
                                    '${d['storageFreeBytes'] is num ? ' · ${l10n.modSyncFreeSpace}: ${formatBytes((d['storageFreeBytes'] as num).toInt())}' : ''}',
                              if (d['lastError'] != null &&
                                  d['lastError'].toString().isNotEmpty)
                                '${l10n.modSyncLastError}: ${d['lastError']}',
                              if (d['clientVersion'] != null)
                                'Client: ${d['clientVersion']}',
                              if (d['updatedAt'] != null &&
                                  d['updatedAt'] != '')
                                '${l10n.modSyncLastSent}: ${d['updatedAt']}',
                              if (_seriesFilter != null)
                                l10n.modDevicesThisSeries(
                                  _seriesCountsForDevice(
                                    d,
                                    _seriesFilter!,
                                  ).downloaded,
                                  _seriesCountsForDevice(
                                    d,
                                    _seriesFilter!,
                                  ).failed,
                                ),
                            ].join('\n'),
                          ),
                          isThreeLine: true,
                          trailing: PopupMenuButton<String>(
                            tooltip: l10n.modSyncRemoveDevice,
                            onSelected: (value) {
                              if (value == 'rename') {
                                _renameDevice(d);
                              } else if (value == 'remove') {
                                final id = d['deviceId']?.toString();
                                if (id != null && id.isNotEmpty) {
                                  _removeDevice(id);
                                }
                              }
                            },
                            itemBuilder: (context) => [
                              PopupMenuItem<String>(
                                value: 'rename',
                                child: Text(l10n.modDevicesRename),
                              ),
                              PopupMenuItem<String>(
                                value: 'remove',
                                child: Text(l10n.modSyncRemoveDevice),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}
