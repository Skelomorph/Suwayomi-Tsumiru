// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: devices & sync screen backed by the Suwayomi Server Mod API.

import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../global_providers/global_providers.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../offline/data/keep_rule_sync.dart';
import '../../offline/presentation/offline_settings_format.dart';
import '../data/cross_device_downloads.dart';
import '../data/mod_server_api.dart';
import '../data/mod_sync_scheduler.dart';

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

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _frequency = prefs.getInt(kModSyncFrequencyKey) ?? kDefaultModSyncSeconds;
    _lastSentMs = prefs.getInt(kModLastSyncMsKey);
    _scheduleAutoRefresh();
    _refresh();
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
    final devices = (data?['devices'] as List?)?.cast<Map>() ?? const [];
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
                          subtitle: Text(l10n.modDevicesSubtitle),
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
                    if (devices.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          l10n.modDevicesEmpty,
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
                              if (d['clientVersion'] != null)
                                'Client: ${d['clientVersion']}',
                              if (d['updatedAt'] != null &&
                                  d['updatedAt'] != '')
                                '${l10n.modSyncLastSent}: ${d['updatedAt']}',
                            ].join('\n'),
                          ),
                          isThreeLine: true,
                          trailing: PopupMenuButton<String>(
                            tooltip: l10n.modSyncRemoveDevice,
                            onSelected: (value) {
                              if (value == 'remove') {
                                final id = d['deviceId']?.toString();
                                if (id != null && id.isNotEmpty) {
                                  _removeDevice(id);
                                }
                              }
                            },
                            itemBuilder: (context) => [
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
