// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: unit tests for queue limits, per-series overrides and local archives.

import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/local_library/data/local_comic_store.dart';
import 'package:tsumiru/src/features/offline/data/offline_queue_limits.dart';
import 'package:tsumiru/src/features/settings/data/manga_overrides.dart';

Future<SharedPreferences> _prefs([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  group('queue scheduling limits', () {
    test('max queued chapters clamps to 0..100', () async {
      final prefs = await _prefs();
      expect(queueMaxChaptersOf(prefs), kDefaultQueueMaxChapters);
      await prefs.setInt(kQueueMaxChaptersPref, 500);
      expect(queueMaxChaptersOf(prefs), 100);
      await prefs.setInt(kQueueMaxChaptersPref, -5);
      expect(queueMaxChaptersOf(prefs), 0);
      expect(availableQueueSlots(maxQueued: 50, queuedPlusDownloading: 12), 38);
      expect(availableQueueSlots(maxQueued: 50, queuedPlusDownloading: 70), 0);
      expect(
        availableQueueSlots(maxQueued: 0, queuedPlusDownloading: 70),
        isNull,
      );
    });

    test('window is open when disabled or start equals end', () async {
      final prefs = await _prefs();
      expect(
        isWithinDownloadWindow(prefs, at: DateTime(2026, 1, 1, 12)),
        isTrue,
      );

      await prefs.setBool(kDownloadWindowEnabledPref, true);
      await prefs.setInt(kDownloadWindowStartPref, 4);
      await prefs.setInt(kDownloadWindowEndPref, 4);
      expect(
        isWithinDownloadWindow(prefs, at: DateTime(2026, 1, 1, 12)),
        isTrue,
      );
      expect(nextDownloadWindowStart(prefs, DateTime(2026, 1, 1, 12)), isNull);
    });

    test('daytime and overnight windows gate correctly', () async {
      final prefs = await _prefs({
        kDownloadWindowEnabledPref: true,
        kDownloadWindowStartPref: 9,
        kDownloadWindowEndPref: 17,
      });
      expect(
        isWithinDownloadWindow(prefs, at: DateTime(2026, 1, 1, 8)),
        isFalse,
      );
      expect(
        isWithinDownloadWindow(prefs, at: DateTime(2026, 1, 1, 9)),
        isTrue,
      );
      expect(
        isWithinDownloadWindow(prefs, at: DateTime(2026, 1, 1, 17)),
        isFalse,
      );
      expect(
        nextDownloadWindowStart(prefs, DateTime(2026, 1, 1, 8)),
        DateTime(2026, 1, 1, 9),
      );

      await prefs.setInt(kDownloadWindowStartPref, 22);
      await prefs.setInt(kDownloadWindowEndPref, 6);
      expect(
        isWithinDownloadWindow(prefs, at: DateTime(2026, 1, 1, 23)),
        isTrue,
      );
      expect(
        isWithinDownloadWindow(prefs, at: DateTime(2026, 1, 1, 2)),
        isTrue,
      );
      expect(
        isWithinDownloadWindow(prefs, at: DateTime(2026, 1, 1, 12)),
        isFalse,
      );
      expect(
        nextDownloadWindowStart(prefs, DateTime(2026, 1, 1, 12)),
        DateTime(2026, 1, 1, 22),
      );
      expect(
        nextDownloadWindowBoundary(prefs, DateTime(2026, 1, 1, 12)),
        DateTime(2026, 1, 1, 22),
      );
      expect(
        nextDownloadWindowBoundary(prefs, DateTime(2026, 1, 1, 23)),
        DateTime(2026, 1, 2, 6),
      );
      expect(
        nextDownloadWindowBoundary(prefs, DateTime(2026, 1, 1, 2)),
        DateTime(2026, 1, 1, 6),
      );
      expect(
        nextDownloadWindowBoundary(prefs, DateTime(2026, 1, 1, 5, 59)),
        DateTime(2026, 1, 1, 6),
      );
      expect(
        nextDownloadWindowBoundary(prefs, DateTime(2026, 1, 1, 6)),
        DateTime(2026, 1, 1, 22),
      );
    });
  });

  group('per-series overrides', () {
    test('defaults keep notifications and background downloads on', () async {
      final prefs = await _prefs();
      final o = mangaOverridesFor(prefs, 42);
      expect(o.muteNotifications, isFalse);
      expect(o.backgroundDownloads, isTrue);
      expect(mutedNotificationMangaIds(prefs), isEmpty);
    });

    test(
      'persists mute and background download flags, removes defaults',
      () async {
        final prefs = await _prefs();
        await writeMangaOverride(
          prefs,
          7,
          muteNotifications: true,
          backgroundDownloads: false,
        );
        expect(mangaOverridesFor(prefs, 7).muteNotifications, isTrue);
        expect(mangaOverridesFor(prefs, 7).backgroundDownloads, isFalse);
        expect(mutedNotificationMangaIds(prefs), {7});

        await writeMangaOverride(prefs, 7, muteNotifications: false);
        expect(mangaOverridesFor(prefs, 7).muteNotifications, isFalse);
        expect(mangaOverridesFor(prefs, 7).backgroundDownloads, isFalse);
        expect(mutedNotificationMangaIds(prefs), isEmpty);

        await writeMangaOverride(prefs, 7, backgroundDownloads: true);
        expect(readMangaOverrides(prefs), isEmpty);
      },
    );

    test('ignores malformed stored json', () async {
      final prefs = await _prefs({kMangaOverridesKey: '{not json'});
      expect(readMangaOverrides(prefs), isEmpty);
      final prefs2 = await _prefs({
        kMangaOverridesKey: '{"bad":{"mute":true},"8":{"mute":true}}',
      });
      expect(readMangaOverrides(prefs2).keys, [8]);
    });
  });

  group('local archive reader', () {
    test('reads image pages in order and skips non-images', () async {
      final dir = await Directory.systemTemp.createTemp('tsumiru-local-');
      addTearDown(() => dir.delete(recursive: true));
      final archive = Archive()
        ..addFile(ArchiveFile('002.png', 3, [1, 2, 3]))
        ..addFile(ArchiveFile('001.jpg', 2, [4, 5]))
        ..addFile(ArchiveFile('notes.txt', 2, [9, 9]))
        ..addFile(ArchiveFile('__MACOSX/._001.jpg', 2, [0, 0]));
      final file = File('${dir.path}/sample.cbz')
        ..writeAsBytesSync(ZipEncoder().encode(archive));
      final comic = LocalComic(
        file: file,
        name: 'sample.cbz',
        size: file.lengthSync(),
      );
      expect(comic.isArchiveReadable, isTrue);
      expect(comic.isPdf, isFalse);
      final pages = await readLocalArchivePages(comic);
      expect(pages, [
        [4, 5],
        [1, 2, 3],
      ]);
    });

    test('detects extensions', () {
      final pdf = LocalComic(file: File('x.pdf'), name: 'x.PDF', size: 1);
      expect(pdf.isPdf, isTrue);
      expect(pdf.isArchiveReadable, isFalse);
      final zip = LocalComic(file: File('x.zip'), name: 'x.ZIP', size: 1);
      expect(zip.isArchiveReadable, isTrue);
    });
  });
}
