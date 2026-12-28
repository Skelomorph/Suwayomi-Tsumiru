// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: device-local backup/restore (settings, keep rules/offline DB) + WebDAV upload.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../../../../global_providers/global_providers.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/file_picker_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../offline/data/offline_runtime_storage.dart';
import '../../../widgets/settings_group_card/settings_group_card.dart';

const _deviceNameKey = 'mod_device_name';
const _backupFormat = 'tsumiru-mod-local-backup';

String _safeName(String value) {
  final v = value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');
  return v.isEmpty ? 'device' : v;
}

Future<String> loadModDeviceName(WidgetRef ref) async {
  final prefs = ref.read(sharedPreferencesProvider);
  final saved = prefs.getString(_deviceNameKey);
  if (saved != null && saved.trim().isNotEmpty) return saved.trim();
  final def = Platform.isIOS
      ? 'iOS Device'
      : (Platform.isAndroid ? 'Android Device' : Platform.operatingSystem);
  await prefs.setString(_deviceNameKey, def);
  return def;
}

Map<String, Object?> _encodePref(Object? v) {
  if (v == null) return {'t': 'null'};
  if (v is bool) return {'t': 'bool', 'v': v};
  if (v is int) return {'t': 'int', 'v': v};
  if (v is double) return {'t': 'double', 'v': v};
  if (v is String) return {'t': 'string', 'v': v};
  if (v is List<String>) return {'t': 'stringList', 'v': v};
  return {'t': 'skip'};
}

Future<Uint8List?> buildLocalBackup(WidgetRef ref) async {
  final prefs = ref.read(sharedPreferencesProvider);
  final device = await loadModDeviceName(ref);
  final prefValues = <String, Object?>{};
  for (final k in prefs.getKeys()) {
    prefValues[k] = _encodePref(prefs.get(k));
  }
  final files = <String, List<int>>{};
  final runtime = ref.read(offlineRuntimeStorageProvider);
  if (runtime != null) {
    try {
      await runtime.db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    } catch (_) {}
    final dbFile = File('${runtime.paths.baseDir}/catalog.sqlite');
    if (await dbFile.exists()) {
      files['catalog.sqlite'] = await dbFile.readAsBytes();
    }
  }
  final manifest = {
    'format': _backupFormat,
    'version': 1,
    'device': device,
    'created': DateTime.now().toUtc().toIso8601String(),
    'platform': Platform.operatingSystem,
    'prefs': prefValues,
  };
  final archive = Archive();
  archive.addFile(
    ArchiveFile.bytes('manifest.json', utf8.encode(jsonEncode(manifest))),
  );
  files.forEach((name, bytes) {
    archive.addFile(ArchiveFile.bytes(name, bytes));
  });
  final encoded = ZipEncoder().encode(archive);
  return Uint8List.fromList(encoded);
}

Future<int> restoreLocalBackupBytes(WidgetRef ref, Uint8List bytes) async {
  final archive = ZipDecoder().decodeBytes(bytes, verify: true);
  ArchiveFile? find(String name) =>
      archive.files.where((f) => f.name == name).firstOrNull;
  final manifestFile = find('manifest.json');
  if (manifestFile == null) throw const FormatException('manifest missing');
  final manifest =
      jsonDecode(utf8.decode(manifestFile.content)) as Map<String, dynamic>;
  if (manifest['format'] != _backupFormat) {
    throw const FormatException('not a Tsumiru Mod backup');
  }
  final prefs = ref.read(sharedPreferencesProvider);
  final prefMap = (manifest['prefs'] as Map?)?.cast<String, dynamic>() ?? {};
  for (final k in prefs.getKeys().toList()) {
    await prefs.remove(k);
  }
  for (final entry in prefMap.entries) {
    final m = (entry.value as Map?)?.cast<String, dynamic>();
    if (m == null) continue;
    final v = m['v'];
    switch (m['t']) {
      case 'bool':
        if (v is bool) await prefs.setBool(entry.key, v);
      case 'int':
        if (v is int) await prefs.setInt(entry.key, v);
      case 'double':
        if (v is num) await prefs.setDouble(entry.key, v.toDouble());
      case 'string':
        if (v is String) await prefs.setString(entry.key, v);
      case 'stringList':
        if (v is List) {
          await prefs.setStringList(entry.key, v.map((e) => '$e').toList());
        }
    }
  }
  final dbFile = find('catalog.sqlite');
  final runtime = ref.read(offlineRuntimeStorageProvider);
  if (dbFile != null && runtime != null) {
    try {
      await runtime.db.close();
    } catch (_) {}
    final target = File('${runtime.paths.baseDir}/catalog.sqlite');
    await target.writeAsBytes(dbFile.content, flush: true);
    for (final suffix in const ['-wal', '-shm']) {
      final f = File('${target.path}.$suffix');
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
  return 1;
}

Future<bool> uploadBackupToWebDav(
  String url,
  String username,
  String password,
  Uint8List bytes,
) async {
  final uri = Uri.parse(url);
  final req = http.Request('PUT', uri)
    ..headers['Content-Type'] = 'application/zip'
    ..bodyBytes = bytes;
  if (username.isNotEmpty || password.isNotEmpty) {
    req.headers['Authorization'] =
        'Basic ${base64Encode(utf8.encode('$username:$password'))}';
  }
  final streamed = await req.send().timeout(const Duration(seconds: 60));
  return streamed.statusCode >= 200 && streamed.statusCode < 300;
}

class LocalBackupSection extends ConsumerWidget {
  const LocalBackupSection({super.key});

  Future<String> _deviceName(WidgetRef ref) => loadModDeviceName(ref);

  Future<void> _editDeviceName(WidgetRef ref, BuildContext context) async {
    final controller = TextEditingController(text: await _deviceName(ref));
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
      await ref.read(sharedPreferencesProvider).setString(
        _deviceNameKey,
        result,
      );
    }
  }

  Future<void> _export(WidgetRef ref, BuildContext context) async {
    final toast = ref.read(toastProvider);
    try {
      final bytes = await buildLocalBackup(ref);
      if (bytes == null) return;
      final device = _safeName(await _deviceName(ref));
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
        RegExp(r'[:.]'),
        '-',
      );
      final name = 'tsumiru-$device-$stamp.tsumiru.zip';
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

  Future<void> _webdav(WidgetRef ref, BuildContext context) async {
    final toast = ref.read(toastProvider);
    final urlCtl = TextEditingController();
    final userCtl = TextEditingController();
    final passCtl = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.modBackupWebDavTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l10n.modBackupWebDavBody),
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
                labelText: context.l10n.modBackupWebDavPass,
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
            child: Text(context.l10n.modBackupWebDavUpload),
          ),
        ],
      ),
    );
    if (go != true) return;
    try {
      final bytes = await buildLocalBackup(ref);
      if (bytes == null) return;
      final device = _safeName(await _deviceName(ref));
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
        RegExp(r'[:.]'),
        '-',
      );
      var url = urlCtl.text.trim();
      if (url.endsWith('/')) url = '$url' 'tsumiru-$device-$stamp.tsumiru.zip';
      final ok = await uploadBackupToWebDav(
        url,
        userCtl.text.trim(),
        passCtl.text,
        bytes,
      );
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                future: _deviceName(ref),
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
              title: Text(context.l10n.modBackupWebDavTitle),
              subtitle: Text(context.l10n.modBackupWebDavSubtitle),
              onTap: () => _webdav(ref, context),
            ),
          ],
        ),
      ],
    );
  }
}
