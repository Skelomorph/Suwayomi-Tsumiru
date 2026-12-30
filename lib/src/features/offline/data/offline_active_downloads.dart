// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: lightweight data source for the Active On Device downloads tab.

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../global_providers/global_providers.dart';
import 'offline_download_providers.dart';
import 'offline_queue_limits.dart';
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

class OfflineQueueLimitStatus {
  const OfflineQueueLimitStatus({
    required this.pending,
    required this.maxQueued,
  });

  final int pending;
  final int maxQueued;

  bool get overflow => maxQueued > 0 && pending > maxQueued;
}

/// Pending queue size vs the configured device cap for the trim banner.
final offlineQueueLimitProvider =
    StreamProvider<OfflineQueueLimitStatus>((ref) {
      if (!ref.watch(offlineActiveProvider)) {
        return Stream.value(
          const OfflineQueueLimitStatus(pending: 0, maxQueued: 0),
        );
      }
      final prefs = ref.watch(sharedPreferencesProvider);
      final maxQueued = queueMaxChaptersOf(prefs);
      if (maxQueued <= 0) {
        return Stream.value(
          OfflineQueueLimitStatus(pending: 0, maxQueued: maxQueued),
        );
      }
      return ref
          .watch(offlineDatabaseProvider)
          .watchPendingCount()
          .map(
            (pending) =>
                OfflineQueueLimitStatus(pending: pending, maxQueued: maxQueued),
          );
    });
