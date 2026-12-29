// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: device-local backup/restore data + scheduled backups + WebDAV.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:workmanager/workmanager.dart';

import '../../../../../features/auth/data/secure_credentials_provider.dart';
import '../../../../offline/data/account_storage_paths.dart';
import '../../../../offline/data/offline_storage_identity.dart';

const kLocalBackupTask = 'tsumiru.localBackup';
const kLocalBackupPeriodicName = 'tsumiru.localBackup.periodic';

const kModDeviceNameKey = 'mod_device_name';
const kLocalBackupFormat = 'tsumiru-mod-local-backup';

const kAutoBackupEnabledKey = 'mod_auto_backup_enabled';
const kAutoBackupIntervalDaysKey = 'mod_auto_backup_interval_days';
const kAutoBackupKeepKey = 'mod_auto_backup_keep';
const kAutoBackupWebDavKey = 'mod_auto_backup_webdav';
const kBackupWebDavUrlKey = 'mod_backup_webdav_url';
const kBackupWebDavUserKey = 'mod_backup_webdav_user';
const kBackupWebDavPassKey = 'mod_backup_webdav_pass';
const kAutoBackupLastKey = 'mod_auto_backup_last_utc';

String safeBackupDeviceName(String value) {
  final v = value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');
  return v.isEmpty ? 'device' : v;
}

String defaultBackupDeviceName() {
  if (kIsWeb) return 'Device';
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
      return 'iOS Device';
    case TargetPlatform.android:
      return 'Android Device';
    case TargetPlatform.macOS:
      return 'macOS Device';
    case TargetPlatform.windows:
      return 'Windows Device';
    case TargetPlatform.linux:
      return 'Linux Device';
    case TargetPlatform.fuchsia:
      return 'Device';
  }
}

Future<String> loadOrCreateDeviceName(SharedPreferences prefs) async {
  final saved = prefs.getString(kModDeviceNameKey);
  if (saved != null && saved.trim().isNotEmpty) return saved.trim();
  final def = defaultBackupDeviceName();
  await prefs.setString(kModDeviceNameKey, def);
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

/// Resolves the active offline catalogue directory the same way the archive
/// worker does (root, non-account, or account-scoped storage).
Future<String> resolveOfflineBaseDir(SharedPreferences prefs) async {
  final support = await getApplicationSupportDirectory();
  final root = p.join(support.path, 'offline');
  var candidate = root;
  if (prefs.getBool(offlineNonAccountScopedKey) == true) {
    candidate = nonAccountStoragePath(root);
  } else if (prefs.getBool(offlineAccountScopedKey) == true) {
    final catalog = prefs.getString(offlineCatalogServerIdKey(prefs));
    if (catalog != null) {
      try {
        candidate = accountStoragePath(root, catalog);
      } catch (_) {}
    }
  }
  if (await File(p.join(candidate, 'catalog.sqlite')).exists()) {
    return candidate;
  }
  final nonAccount = nonAccountStoragePath(root);
  if (await File(p.join(nonAccount, 'catalog.sqlite')).exists()) {
    return nonAccount;
  }
  final accounts = Directory(p.join(root, 'accounts'));
  if (await accounts.exists()) {
    String? best;
    DateTime? bestTime;
    await for (final entry in accounts.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final catalog = File(p.join(entry.path, 'catalog.sqlite'));
      if (!await catalog.exists()) continue;
      final modified = await catalog.lastModified();
      if (bestTime == null || modified.isAfter(bestTime)) {
        bestTime = modified;
        best = entry.path;
      }
    }
    if (best != null) return best;
  }
  return candidate;
}

/// Writes a validated backup archive to a pending slot; applied at next launch.
Future<void> stageLocalRestore(Uint8List bytes) async {
  final support = await getApplicationSupportDirectory();
  await Directory(support.path).create(recursive: true);
  final pending = File(p.join(support.path, 'pending-restore.tsumiru.zip'));
  final tmp = File('${pending.path}.tmp');
  await tmp.writeAsBytes(bytes, flush: true);
  if (await pending.exists()) await pending.delete();
  await tmp.rename(pending.path);
}

/// Applies a staged backup before providers/offline storage open. Safe to call
/// on every launch; returns true if a restore was applied.
Future<bool> applyPendingLocalRestore(SharedPreferences prefs) async {
  File? pending;
  try {
    final support = await getApplicationSupportDirectory();
    pending = File(p.join(support.path, 'pending-restore.tsumiru.zip'));
    if (!await pending.exists()) return false;
    final bytes = await pending.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    ArchiveFile? manifestFile;
    ArchiveFile? dbFile;
    for (final f in archive.files) {
      if (f.name == 'manifest.json') manifestFile = f;
      if (f.name == 'catalog.sqlite') dbFile = f;
    }
    if (manifestFile == null) {
      await pending.delete();
      return false;
    }
    final manifest =
        jsonDecode(utf8.decode(manifestFile.content)) as Map<String, dynamic>;
    if (manifest['format'] != kLocalBackupFormat) {
      await pending.delete();
      return false;
    }
    Uint8List? dbBytes;
    if (dbFile != null) {
      final raw = dbFile.content;
      if (raw.length < 16 ||
          String.fromCharCodes(raw.take(15)) != 'SQLite format 3') {
        await pending.delete();
        return false;
      }
      dbBytes = Uint8List.fromList(raw);
    }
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
    if (dbBytes != null) {
      final baseDir = await resolveOfflineBaseDir(prefs);
      await Directory(baseDir).create(recursive: true);
      final target = File(p.join(baseDir, 'catalog.sqlite'));
      for (final suffix in const ['-wal', '-shm', '-journal']) {
        final f = File('${target.path}$suffix');
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      final tmp = File('${target.path}.restore.tmp');
      await tmp.writeAsBytes(dbBytes, flush: true);
      if (await target.exists()) await target.delete();
      await tmp.rename(target.path);
    }
    await pending.delete();
    await syncAutoBackupSchedule(prefs);
    return true;
  } catch (_) {
    return false;
  }
}

/// Consistent snapshot of a SQLite catalogue (including WAL contents), with a
/// plain-file fallback for unusual filesystems.
Future<Uint8List?> snapshotSqliteDatabase(String databasePath) async {
  final source = File(databasePath);
  if (!await source.exists()) return null;
  File? outFile;
  try {
    final tmp = await getTemporaryDirectory();
    outFile = File(
      p.join(
        tmp.path,
        'tsumiru-backup-${DateTime.now().microsecondsSinceEpoch}.sqlite',
      ),
    );
    final db = sqlite3.open(databasePath);
    try {
      db.execute('PRAGMA busy_timeout = 5000');
      final escaped = outFile.path.replaceAll("'", "''");
      db.execute("VACUUM INTO '$escaped'");
    } finally {
      db.close();
    }
    if (await outFile.exists() && await outFile.length() > 0) {
      return await outFile.readAsBytes();
    }
  } catch (_) {
    try {
      final db = sqlite3.open(databasePath);
      try {
        db.execute('PRAGMA busy_timeout = 5000');
        db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      } finally {
        db.close();
      }
    } catch (_) {}
  } finally {
    try {
      if (outFile != null && await outFile.exists()) {
        await outFile.delete();
      }
    } catch (_) {}
  }
  try {
    return await source.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<Uint8List> buildLocalBackupBytes({
  required SharedPreferences prefs,
  required String device,
  String? databasePath,
}) async {
  final prefValues = <String, Object?>{};
  for (final k in prefs.getKeys()) {
    prefValues[k] = _encodePref(prefs.get(k));
  }
  final files = <String, List<int>>{};
  if (databasePath != null) {
    final snapshot = await snapshotSqliteDatabase(databasePath);
    if (snapshot != null) {
      files['catalog.sqlite'] = snapshot;
    }
  }
  final manifest = {
    'format': kLocalBackupFormat,
    'version': 1,
    'device': device,
    'created': DateTime.now().toUtc().toIso8601String(),
    'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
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

String backupFileName(String device) {
  final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
    RegExp(r'[:.]'),
    '-',
  );
  return 'tsumiru-${safeBackupDeviceName(device)}-$stamp.tsumiru.zip';
}

Future<Directory> localBackupDirectory() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}/TsumiruBackups');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

Future<int> pruneLocalBackups(Directory dir, int keep) async {
  final files = await dir
      .list()
      .where((e) => e is File && e.path.endsWith('.tsumiru.zip'))
      .cast<File>()
      .toList();
  files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  var removed = 0;
  for (final f in files.skip(keep.clamp(1, 100))) {
    try {
      await f.delete();
      removed++;
    } catch (_) {}
  }
  return removed;
}

Future<File> saveBackupToAppDir(
  SharedPreferences prefs,
  Uint8List bytes, {
  required String device,
}) async {
  final dir = await localBackupDirectory();
  final file = File('${dir.path}/${backupFileName(device)}');
  await file.writeAsBytes(bytes, flush: true);
  final keep = (prefs.getInt(kAutoBackupKeepKey) ?? 3).clamp(1, 100);
  await pruneLocalBackups(dir, keep);
  return file;
}

Future<bool> uploadBackupToWebDav(
  String url,
  String username,
  String password,
  Uint8List bytes,
) async {
  final uri = Uri.parse(url);
  final headers = <String, String>{'Content-Type': 'application/zip'};
  if (username.isNotEmpty || password.isNotEmpty) {
    headers['Authorization'] =
        'Basic ${base64Encode(utf8.encode('$username:$password'))}';
  }
  final resp = await http
      .put(uri, headers: headers, body: bytes)
      .timeout(const Duration(seconds: 60));
  return resp.statusCode >= 200 && resp.statusCode < 300;
}

Future<String?> readWebDavPassword() async {
  try {
    return await readSecureOrAbsent(kSecureStorage, kBackupWebDavPassKey);
  } catch (_) {
    return null;
  }
}

Future<bool> runScheduledLocalBackup() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(kAutoBackupEnabledKey) != true) return true;
    final device = await loadOrCreateDeviceName(prefs);
    final baseDir = await resolveOfflineBaseDir(prefs);
    final dbPath = p.join(baseDir, 'catalog.sqlite');
    final bytes = await buildLocalBackupBytes(
      prefs: prefs,
      device: device,
      databasePath: dbPath,
    );
    await saveBackupToAppDir(prefs, bytes, device: device);
    await prefs.setString(
      kAutoBackupLastKey,
      DateTime.now().toUtc().toIso8601String(),
    );
    if (prefs.getBool(kAutoBackupWebDavKey) == true) {
      final url = prefs.getString(kBackupWebDavUrlKey)?.trim() ?? '';
      if (url.isNotEmpty) {
        final user = prefs.getString(kBackupWebDavUserKey) ?? '';
        final pass = await readWebDavPassword() ?? '';
        final target =
            '${url.endsWith('/') ? url : '$url/'}'
            '${backupFileName(device)}';
        await uploadBackupToWebDav(target, user, pass, bytes);
      }
    }
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> syncAutoBackupSchedule(SharedPreferences prefs) async {
  if (kIsWeb) return;
  if (defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return;
  }
  try {
    final enabled = prefs.getBool(kAutoBackupEnabledKey) == true;
    if (!enabled) {
      await Workmanager().cancelByUniqueName(kLocalBackupPeriodicName);
      return;
    }
    final days = (prefs.getInt(kAutoBackupIntervalDaysKey) ?? 7).clamp(1, 30);
    final webdav = prefs.getBool(kAutoBackupWebDavKey) == true;
    await Workmanager().registerPeriodicTask(
      kLocalBackupPeriodicName,
      kLocalBackupTask,
      frequency: Duration(days: days),
      constraints: Constraints(
        networkType: webdav ? NetworkType.connected : NetworkType.notRequired,
      ),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  } catch (_) {}
}
