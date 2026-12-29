// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: opt-in cross-device download sync using the server mod state.

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../global_providers/global_providers.dart';
import '../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../offline/data/offline_database.dart';
import '../../offline/data/offline_download_providers.dart';
import '../../offline/data/offline_runtime_storage.dart';
import '../../offline/data/offline_types.dart';
import 'manga_overrides.dart';

const kCrossDeviceAutoDownloadKey = 'mod_cross_device_auto_download';

/// Queues chapters reported as downloaded on another synced device.
/// Returns how many local downloads were started/queued (capped at [limit]).
Future<int> downloadCrossDeviceMissing(
  ProviderContainer container, {
  Map<String, Object?>? syncResponse,
  BuildContext? context,
  int limit = 25,
  bool includeErrors = false,
}) async {
  try {
    final runtime = container.read(offlineRuntimeStorageProvider);
    if (runtime == null) return 0;
    final prefs = container.read(sharedPreferencesProvider);
    final merged = syncResponse?['mergedDownloadedChapterIds'];
    if (merged is! List) return 0;
    final ids = <int>[
      for (final v in merged)
        if (v is num) v.toInt(),
    ];
    if (ids.isEmpty) return 0;
    var started = 0;
    var metadataProbes = 0;
    final maxMetadataProbes = limit * 2;
    for (final id in ids) {
      if (started >= limit || metadataProbes >= maxMetadataProbes) break;
      var chapter = await runtime.db.chapterById(id);
      if (chapter == null) {
        // A fresh device may not have this series' chapter list mirrored yet.
        // Resolve just this chapter so the existing download path can queue it.
        metadataProbes++;
        try {
          final dto = await container
              .read(mangaBookRepositoryProvider)
              .getChapter(chapterId: id);
          if (dto == null) continue;
          if (await runtime.db.mangaById(dto.mangaId) == null) continue;
          if (!mangaOverridesFor(prefs, dto.mangaId).backgroundDownloads) {
            continue;
          }
          await runtime.db.upsertChapterMetadata(
            id: dto.id,
            mangaId: dto.mangaId,
            name: dto.name,
            chapterIndex: dto.sourceOrder,
            chapterNumber: dto.chapterNumber,
            scanlator: dto.scanlator,
            uploadDate: dto.uploadDate,
            fetchedAt: dto.fetchedAt,
            isRead: dto.user.isRead,
            syncedIsRead: dto.user.isRead,
            lastPageRead: dto.user.lastPageRead,
            isBookmarked: dto.user.isBookmarked,
            serverIsDownloaded: dto.user.isDownloaded,
            pageCount: dto.pageCount,
            updatedAt: DateTime.now(),
            lastReadAt: dto.user.lastReadAt,
          );
          chapter = await runtime.db.chapterById(id);
        } catch (_) {
          continue;
        }
      }
      if (chapter == null) continue;
      if (chapter.deviceState == OfflineDeviceState.downloaded ||
          chapter.deviceState == OfflineDeviceState.queued ||
          chapter.deviceState == OfflineDeviceState.downloading) {
        continue;
      }
      if (chapter.deviceState == OfflineDeviceState.error && !includeErrors) {
        continue;
      }
      if (!mangaOverridesFor(prefs, chapter.mangaId).backgroundDownloads) {
        continue;
      }
      try {
        if (context != null && context.mounted) {
          await saveChapterToDeviceWithContainer(
            container,
            id,
            context: context,
          );
        } else {
          await saveChapterToDeviceWithContainer(container, id);
        }
      } catch (_) {
        continue;
      }
      final latest = await runtime.db.chapterById(id);
      if (latest != null &&
          (latest.deviceState == OfflineDeviceState.queued ||
              latest.deviceState == OfflineDeviceState.downloading ||
              latest.deviceState == OfflineDeviceState.downloaded)) {
        started++;
      }
    }
    return started;
  } catch (_) {
    return 0;
  }
}
