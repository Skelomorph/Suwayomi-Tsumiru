// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: local files library (CBZ/ZIP) stored in the app's documents dir.

import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

const kLocalComicExtensions = ['cbz', 'zip', 'pdf'];

class LocalComic {
  const LocalComic({
    required this.file,
    required this.name,
    required this.size,
  });

  final File file;
  final String name;
  final int size;

  String get extension {
    final parts = name.split('.');
    return parts.length < 2 ? '' : parts.last.toLowerCase();
  }

  bool get isPdf => extension == 'pdf';
  bool get isArchiveReadable => extension == 'cbz' || extension == 'zip';
}

Future<Directory> localComicsDirectory() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}/LocalComics');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

Future<List<LocalComic>> listLocalComics() async {
  final dir = await localComicsDirectory();
  final out = <LocalComic>[];
  await for (final entity in dir.list()) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    if (!kLocalComicExtensions.contains(ext)) continue;
    try {
      final stat = await entity.stat();
      out.add(LocalComic(file: entity, name: name, size: stat.size));
    } catch (_) {}
  }
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

Future<int> importLocalComics() async {
  final f = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: kLocalComicExtensions,
  );
  if (f == null) return 0;
  final path = f.path;
  if (path == null || path.isEmpty) return 0;
  final source = File(path);
  if (!await source.exists()) return 0;
  var name = f.name.replaceAll(RegExp(r'[\\\/]'), '_').trim();
  if (name.isEmpty) name = 'comic.cbz';
  final dotIndex = name.lastIndexOf('.');
  final ext = dotIndex >= 0 ? name.substring(dotIndex + 1).toLowerCase() : '';
  if (ext.isEmpty) {
    name = '$name.cbz';
  } else if (!kLocalComicExtensions.contains(ext)) {
    return 0;
  }
  final dir = await localComicsDirectory();
  var target = File('${dir.path}/$name');
  var n = 1;
  while (await target.exists()) {
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    target = File('${dir.path}/$base (${n++})$ext');
  }
  try {
    await source.copy(target.path);
    return 1;
  } catch (_) {
    return 0;
  }
}

Future<void> deleteLocalComic(LocalComic comic) async {
  try {
    if (await comic.file.exists()) await comic.file.delete();
  } catch (_) {}
}

class LocalComicArchive {
  LocalComicArchive._(this.comic, this._input, this._pages);

  final LocalComic comic;
  final InputFileStream _input;
  final List<ArchiveFile> _pages;

  int get pageCount => _pages.length;

  /// Decompresses only the requested page; compressed archive data stays on disk.
  Uint8List readPage(int index) => _pages[index].content;

  void close() {
    try {
      _input.close();
    } catch (_) {}
  }
}

Future<LocalComicArchive> openLocalComicArchive(LocalComic comic) async {
  final input = InputFileStream(comic.file.path);
  try {
    final archive = ZipDecoder().decodeStream(input, verify: false);
    final entries =
        archive.files
            .where((f) => f.isFile && !f.name.startsWith('__MACOSX/'))
            .where((f) {
              final lower = f.name.toLowerCase();
              return lower.endsWith('.jpg') ||
                  lower.endsWith('.jpeg') ||
                  lower.endsWith('.png') ||
                  lower.endsWith('.webp') ||
                  lower.endsWith('.gif');
            })
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return LocalComicArchive._(comic, input, entries);
  } catch (_) {
    try {
      input.close();
    } catch (_) {}
    rethrow;
  }
}

Future<List<Uint8List>> readLocalArchivePages(LocalComic comic) async {
  final archive = await openLocalComicArchive(comic);
  try {
    return [for (var i = 0; i < archive.pageCount; i++) archive.readPage(i)];
  } finally {
    archive.close();
  }
}
