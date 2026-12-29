// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: devices & sync screen backed by the Suwayomi Server Mod API.

import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../global_providers/global_providers.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../offline/data/keep_rule_sync.dart';
import '../../offline/presentation/offline_settings_format.dart';
import '../data/cross_device_downloads.dart';
import '../data/mod_server_api.dart';

class ModDevicesScreen extends ConsumerStatefulWidget {
  const ModDevicesScreen({super.key});

  @override
  ConsumerState<ModDevicesScreen> createState() => _ModDevicesScreenState();
}

class _ModDevicesScreenState extends ConsumerState<ModDevicesScreen> {
  Map<String, Object?>? _data;
  bool _loading = true;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (mounted) {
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
    });
  }

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final result = await syncModDeviceNow(ref);
    if (!mounted) return;
    setState(() => _syncing = false);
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

  int _countList(Map<String, Object?> data, String key) {
    final list = data[key];
    return list is List ? list.length : 0;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final data = _data;
    final devices = (data?['devices'] as List?)?.cast<Map>() ?? const [];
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
                          title: Text(d['name']?.toString() ?? 'Device'),
                          subtitle: Text(
                            [
                              '${l10n.modDevicesDownloadedLabel}: '
                                  '${((d['downloadedChapterIds'] as List?) ?? const []).length}',
                              '${l10n.modDevicesFailedLabel}: '
                                  '${((d['failedChapterIds'] as List?) ?? const []).length}',
                              if (d['storageUsedBytes'] is num)
                                '${l10n.modDevicesStorageUsed}: '
                                    '${formatBytes((d['storageUsedBytes'] as num).toInt())}',
                            ].join('\n'),
                          ),
                          isThreeLine: true,
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}
