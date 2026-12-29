// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: device-local backup/restore (settings, keep rules/offline DB)
// + scheduled automatic backups + WebDAV upload.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../global_providers/global_providers.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/file_picker_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../auth/data/secure_credentials_provider.dart';
import '../../../../offline/data/offline_runtime_storage.dart';
import '../../../widgets/settings_group_card/settings_group_card.dart';
import '../data/local_backup_service.dart';

Future<Uint8List> buildLocalBackup(WidgetRef ref) async {
  final prefs = ref.read(sharedPreferencesProvider);
  final device = await loadOrCreateDeviceName(prefs);
  final runtime = ref.read(offlineRuntimeStorageProvider);
  String? dbPath;
  if (runtime != null) {
    try {
      await runtime.db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    } catch (_) {}
    dbPath = '${runtime.paths.baseDir}/catalog.sqlite';
  }
  return buildLocalBackupBytes(
    prefs: prefs,
    device: device,
    databasePath: dbPath,
  );
}

Future<int> restoreLocalBackupBytes(WidgetRef ref, Uint8List bytes) async {
  final archive = ZipDecoder().decodeBytes(bytes, verify: true);
  ArchiveFile? find(String name) =>
      archive.files.where((f) => f.name == name).firstOrNull;
  final manifestFile = find('manifest.json');
  if (manifestFile == null) throw const FormatException('manifest missing');
  final manifest =
      jsonDecode(utf8.decode(manifestFile.content)) as Map<String, dynamic>;
  if (manifest['format'] != kLocalBackupFormat) {
    throw const FormatException('not a Tsumiru Mod backup');
  }
  final dbFile = find('catalog.sqlite');
  if (dbFile != null) {
    final raw = dbFile.content;
    if (raw.length < 16 ||
        String.fromCharCodes(raw.take(15)) != 'SQLite format 3') {
      throw const FormatException('catalogue in backup is invalid');
    }
  }
  await stageLocalRestore(bytes);
  return 1;
}

class LocalBackupSection extends ConsumerStatefulWidget {
  const LocalBackupSection({super.key});

  @override
  ConsumerState<LocalBackupSection> createState() => _LocalBackupSectionState();
}

class _LocalBackupSectionState extends ConsumerState<LocalBackupSection> {
  Future<void> _editDeviceName(WidgetRef ref, BuildContext context) async {
    final prefs = ref.read(sharedPreferencesProvider);
    final controller = TextEditingController(
      text: await loadOrCreateDeviceName(prefs),
    );
    if (!context.mounted) return;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.modDeviceNameTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: context.l10n.modDeviceNameLabel,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(context.l10n.save),
          ),
        ],
      ),
    );
    if (result != null && result.isNotEmpty) {
      await prefs.setString(kModDeviceNameKey, result);
      if (mounted) setState(() {});
    }
  }

  Future<void> _export(WidgetRef ref, BuildContext context) async {
    final toast = ref.read(toastProvider);
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      final bytes = await buildLocalBackup(ref);
      final device = safeBackupDeviceName(await loadOrCreateDeviceName(prefs));
      final name = backupFileName(device);
      final result = await FilePicker.saveFile(fileName: name, bytes: bytes);
      if (result != null && context.mounted) {
        toast?.show(context.l10n.modBackupSaved);
      }
    } catch (e) {
      toast?.showError('$e');
    }
  }

  Future<void> _import(WidgetRef ref, BuildContext context) async {
    final toast = ref.read(toastProvider);
    try {
      final file = await FilePickerUtils.pickFile(
        context: context,
        extensions: const ['zip', 'tsumiru'],
      );
      if (file == null || !context.mounted) return;
      final bytes = await file.readAsBytes();
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(context.l10n.modBackupRestoreTitle),
          content: Text(context.l10n.modBackupRestoreBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(
                MaterialLocalizations.of(dialogContext).cancelButtonLabel,
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.l10n.restore),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await restoreLocalBackupBytes(ref, bytes);
      if (context.mounted) toast?.show(context.l10n.modBackupRestored);
    } catch (e) {
      toast?.showError('$e');
    }
  }

  Future<void> _editWebDavSettings(WidgetRef ref, BuildContext context) async {
    final toast = ref.read(toastProvider);
    final prefs = ref.read(sharedPreferencesProvider);
    final storage = ref.read(secureStorageProvider);
    final urlCtl = TextEditingController(
      text: prefs.getString(kBackupWebDavUrlKey) ?? '',
    );
    final userCtl = TextEditingController(
      text: prefs.getString(kBackupWebDavUserKey) ?? '',
    );
    final passCtl = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.modBackupWebDavSettings),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l10n.modBackupWebDavSettingsSubtitle),
            const SizedBox(height: 12),
            TextField(
              controller: urlCtl,
              decoration: InputDecoration(
                labelText: context.l10n.modBackupWebDavUrl,
              ),
            ),
            TextField(
              controller: userCtl,
              decoration: InputDecoration(
                labelText: context.l10n.modBackupWebDavUser,
              ),
            ),
            TextField(
              controller: passCtl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: context.l10n.modBackupWebDavPassKeep,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.l10n.save),
          ),
        ],
      ),
    );
    if (go != true) return;
    await prefs.setString(kBackupWebDavUrlKey, urlCtl.text.trim());
    await prefs.setString(kBackupWebDavUserKey, userCtl.text.trim());
    if (passCtl.text.isNotEmpty) {
      await writeSecure(storage, kBackupWebDavPassKey, passCtl.text);
    }
    final enabled = prefs.getBool(kAutoBackupEnabledKey) == true;
    if (enabled) await syncAutoBackupSchedule(prefs);
    if (context.mounted) toast?.show(context.l10n.modBackupWebDavSaved);
  }

  Future<void> _uploadWebDav(WidgetRef ref, BuildContext context) async {
    final toast = ref.read(toastProvider);
    final prefs = ref.read(sharedPreferencesProvider);
    final url = prefs.getString(kBackupWebDavUrlKey)?.trim() ?? '';
    if (url.isEmpty) {
      await _editWebDavSettings(ref, context);
      return;
    }
    try {
      final bytes = await buildLocalBackup(ref);
      final device = await loadOrCreateDeviceName(prefs);
      final user = prefs.getString(kBackupWebDavUserKey) ?? '';
      final pass = await readWebDavPassword() ?? '';
      final target =
          '${url.endsWith('/') ? url : '$url/'}${backupFileName(device)}';
      final ok = await uploadBackupToWebDav(target, user, pass, bytes);
      if (context.mounted) {
        if (ok) {
          toast?.show(context.l10n.modBackupWebDavDone);
        } else {
          toast?.showError(context.l10n.modBackupWebDavFailed);
        }
      }
    } catch (e) {
      toast?.showError('$e');
    }
  }

  Future<void> _backupNow(WidgetRef ref, BuildContext context) async {
    final toast = ref.read(toastProvider);
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      final bytes = await buildLocalBackup(ref);
      final device = await loadOrCreateDeviceName(prefs);
      await saveBackupToAppDir(prefs, bytes, device: device);
      await prefs.setString(
        kAutoBackupLastKey,
        DateTime.now().toUtc().toIso8601String(),
      );
      if (context.mounted) toast?.show(context.l10n.modBackupNowDone);
    } catch (e) {
      toast?.showError('$e');
    }
  }

  Future<void> _pickNumber(
    WidgetRef ref,
    BuildContext context, {
    required String title,
    required int current,
    required List<int> options,
    required String Function(int) label,
    required Future<void> Function(int) onSelected,
  }) async {
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(title),
        children: [
          for (final v in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, v),
              child: Row(
                children: [
                  Icon(
                    v == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(label(v)),
                ],
              ),
            ),
        ],
      ),
    );
    if (selected != null) {
      await onSelected(selected);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(sharedPreferencesProvider);
    final autoEnabled = prefs.getBool(kAutoBackupEnabledKey) ?? false;
    final interval = (prefs.getInt(kAutoBackupIntervalDaysKey) ?? 7).clamp(
      1,
      30,
    );
    final keep = (prefs.getInt(kAutoBackupKeepKey) ?? 3).clamp(1, 100);
    final webdavAuto = prefs.getBool(kAutoBackupWebDavKey) ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            context.l10n.modLocalBackupSection,
            style: context.textTheme.labelMedium?.copyWith(
              color: context.theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ),
        SettingsGroupCard(
          children: [
            ListTile(
              title: Text(context.l10n.modDeviceNameTitle),
              subtitle: FutureBuilder<String>(
                future: loadOrCreateDeviceName(prefs),
                builder: (_, snap) => Text(snap.data ?? ''),
              ),
              onTap: () => _editDeviceName(ref, context),
            ),
            ListTile(
              title: Text(context.l10n.modLocalBackupExport),
              subtitle: Text(context.l10n.modLocalBackupExportSubtitle),
              onTap: () => _export(ref, context),
            ),
            ListTile(
              title: Text(context.l10n.modLocalBackupImport),
              subtitle: Text(context.l10n.modLocalBackupImportSubtitle),
              onTap: () => _import(ref, context),
            ),
            ListTile(
              title: Text(context.l10n.modBackupWebDavSettings),
              subtitle: Text(context.l10n.modBackupWebDavSettingsSubtitle),
              onTap: () => _editWebDavSettings(ref, context),
            ),
            ListTile(
              title: Text(context.l10n.modBackupWebDavTitle),
              subtitle: Text(context.l10n.modBackupWebDavSubtitle),
              onTap: () => _uploadWebDav(ref, context),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(
            context.l10n.modAutoBackupTitle,
            style: context.textTheme.labelMedium?.copyWith(
              color: context.theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ),
        SettingsGroupCard(
          children: [
            SwitchListTile(
              title: Text(context.l10n.modAutoBackupTitle),
              subtitle: Text(context.l10n.modAutoBackupSubtitle),
              value: autoEnabled,
              onChanged: (v) async {
                await prefs.setBool(kAutoBackupEnabledKey, v);
                await syncAutoBackupSchedule(prefs);
                if (mounted) setState(() {});
              },
            ),
            if (autoEnabled) ...[
              ListTile(
                title: Text(context.l10n.modAutoBackupInterval),
                subtitle: Text(context.l10n.modAutoBackupEveryDays(interval)),
                onTap: () => _pickNumber(
                  ref,
                  context,
                  title: context.l10n.modAutoBackupInterval,
                  current: interval,
                  options: const [1, 3, 7, 14, 30],
                  label: (v) => context.l10n.modAutoBackupEveryDays(v),
                  onSelected: (v) async {
                    await prefs.setInt(kAutoBackupIntervalDaysKey, v);
                    await syncAutoBackupSchedule(prefs);
                  },
                ),
              ),
              ListTile(
                title: Text(context.l10n.modAutoBackupKeep),
                subtitle: Text(context.l10n.modAutoBackupKeepCount(keep)),
                onTap: () => _pickNumber(
                  ref,
                  context,
                  title: context.l10n.modAutoBackupKeep,
                  current: keep,
                  options: const [1, 2, 3, 5, 10],
                  label: (v) => context.l10n.modAutoBackupKeepCount(v),
                  onSelected: (v) async {
                    await prefs.setInt(kAutoBackupKeepKey, v);
                  },
                ),
              ),
              SwitchListTile(
                title: Text(context.l10n.modAutoBackupWebDavTitle),
                subtitle: Text(context.l10n.modAutoBackupWebDavSubtitle),
                value: webdavAuto,
                onChanged: (v) async {
                  await prefs.setBool(kAutoBackupWebDavKey, v);
                  await syncAutoBackupSchedule(prefs);
                  if (mounted) setState(() {});
                },
              ),
            ],
            ListTile(
              title: Text(context.l10n.modBackupNow),
              subtitle: Text(context.l10n.modBackupNowSubtitle),
              onTap: () => _backupNow(ref, context),
            ),
          ],
        ),
      ],
    );
  }
}
