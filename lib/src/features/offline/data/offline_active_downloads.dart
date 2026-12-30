// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: lightweight data source for the Active On Device downloads tab.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'offline_database.dart';
import 'offline_repository.dart';

class OfflineActiveDownload {
  const OfflineActiveDownload({
    required this.mangaId,
    required this.chapterId,
    required this.seriesTitle,
    required this.chapterName,
  });

  final int mangaId;
  final int chapterId;
  final String seriesTitle;
  final String chapterName;
}

/// Chapters currently marked downloading on this device, with their series title.
/// Reads only active rows from the local database; page progress is watched per row.
final offlineActiveDownloadsProvider =
    StreamProvider<List<OfflineActiveDownload>>((ref) {
      if (!ref.watch(offlineActiveProvider)) {
        return Stream.value(const []);
      }
      return ref
          .watch(offlineDatabaseProvider)
          .watchActiveDownloadChapters()
          .map(
            (rows) => [
              for (final row in rows)
                OfflineActiveDownload(
                  mangaId: row.chapter.mangaId,
                  chapterId: row.chapter.id,
                  seriesTitle: row.mangaTitle,
                  chapterName: row.chapter.name,
                ),
            ],
          );
    });
