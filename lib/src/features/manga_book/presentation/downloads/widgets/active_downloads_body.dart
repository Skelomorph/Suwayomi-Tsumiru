// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: Active Server and Active On Device downloads tabs.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/emoticons.dart';
import '../../../../offline/data/offline_active_downloads.dart';
import '../../../../offline/data/offline_download_progress.dart';
import '../../../../offline/data/offline_download_providers.dart';
import '../../../data/downloads/downloads_repository.dart';
import '../../../domain/downloads/downloads_model.dart';
import '../controller/downloads_controller.dart';

class ActiveServerDownload {
  const ActiveServerDownload({
    required this.mangaId,
    required this.chapterId,
    required this.seriesTitle,
    required this.chapterName,
    required this.progress,
    this.sourceName,
    this.downloadedChapters = 0,
    this.totalChapters,
  });

  final int mangaId;
  final int chapterId;
  final String seriesTitle;
  final String chapterName;
  final double progress;
  final String? sourceName;
  final int downloadedChapters;
  final int? totalChapters;
}

/// Filters the already-loaded server queue map to chapters actually downloading.
List<ActiveServerDownload> activeServerDownloads(
  Iterable<DownloadDto> downloads, [
  Map<int, double> progressByChapter = const {},
  Map<int, int> chapterTotals = const {},
]) {
  final active =
      downloads.where((d) => d.state == DownloadState.DOWNLOADING).toList()
        ..sort((a, b) => a.position.compareTo(b.position));
  return [
    for (final d in active)
      ActiveServerDownload(
        mangaId: d.manga.id,
        chapterId: d.chapter.id,
        seriesTitle: d.manga.title,
        chapterName: d.chapter.name,
        sourceName: d.manga.source?.name,
        downloadedChapters: d.manga.user.downloadCount,
        totalChapters: chapterTotals[d.manga.id],
        progress: (progressByChapter[d.chapter.id] ?? d.progress).clamp(
          0.0,
          1.0,
        ),
      ),
  ];
}

int activeDownloadPercent(double progress) =>
    (progress.clamp(0.0, 1.0) * 100).round();

class ActiveServerDownloadsBody extends ConsumerWidget {
  const ActiveServerDownloadsBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Summary polling only transfers active rows + total count (new server).
    final summary = ref.watch(activeServerQueueSummaryProvider);
    if (summary.hasValue) {
      final entries = activeServerDownloads(
        summary.value!.active,
        const {},
        summary.value!.activeChapterTotals,
      );
      return _ActiveServerList(entries: entries);
    }
    if (summary.hasError) {
      // Older servers: fall back to the existing queue map + live progress.
      final downloads = ref.watch(downloadsMapProvider);
      final progress = ref.watch(downloadsProgressProvider);
      final entries = activeServerDownloads(downloads.values, progress);
      return _ActiveServerList(entries: entries);
    }
    return const Center(child: CircularProgressIndicator());
  }
}

/// Polls the lightweight summary query while Active Server / Server pause UI is visible.
/// Transient poll failures are retried instead of killing the stream and falling back
/// to a stale full-queue map; only an initial unsupported-server failure falls back.
final activeServerQueueSummaryProvider =
    StreamProvider.autoDispose<DownloadQueueSummaryData>((ref) async* {
      final repo = ref.watch(downloadsRepositoryProvider);
      var hasValue = false;
      while (true) {
        if (!ref.mounted) return;
        final summary = await repo.getDownloadQueueSummary();
        if (summary != null) {
          hasValue = true;
          yield summary;
        } else if (!hasValue) {
          // Initial failure means this server does not support the summary query;
          // callers fall back to the full queue. After a first value, transient
          // poll failures are retried while keeping the last summary visible.
          throw StateError(
            'downloadQueueSummary is not supported by this server',
          );
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    });

class _ActiveServerList extends StatelessWidget {
  const _ActiveServerList({required this.entries});

  final List<ActiveServerDownload> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Center(
        child: Emoticons(title: context.l10n.downloadsActiveServerEmpty),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final e = entries[index];
        return _ActiveDownloadTile(
          seriesTitle: e.seriesTitle,
          chapterName: e.chapterName,
          sourceName: e.sourceName,
          downloadedChapters: e.downloadedChapters,
          totalChapters: e.totalChapters,
          progress: e.progress,
          onTap: () => MangaRoute(mangaId: e.mangaId).push(context),
        );
      },
    );
  }
}

class ActiveDeviceDownloadsBody extends ConsumerWidget {
  const ActiveDeviceDownloadsBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only chapters with live page progress are actually active; stale DB rows
    // left in `downloading` (pending/queued work after a restart) belong to the
    // pending On device view, not Active.
    final liveProgress = ref.watch(offlineDownloadProgressProvider);
    final entries = (ref.watch(offlineActiveDownloadsProvider).value ??
            const <OfflineActiveDownload>[])
        .where((e) => liveProgress.containsKey(e.chapterId))
        .toList();
    if (entries.isEmpty) {
      return Center(
        child: Emoticons(title: context.l10n.downloadsActiveOnDeviceEmpty),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final e = entries[index];
        return _ActiveDeviceDownloadTile(
          key: ValueKey(e.chapterId),
          entry: e,
        );
      },
    );
  }
}

class _ActiveDeviceDownloadTile extends ConsumerWidget {
  const _ActiveDeviceDownloadTile({super.key, required this.entry});

  final OfflineActiveDownload entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(offlineChapterProgressProvider(entry.chapterId));
    return _ActiveDownloadTile(
      seriesTitle: entry.seriesTitle,
      chapterName: entry.chapterName,
      progress: progress,
      onTap: () => MangaRoute(mangaId: entry.mangaId).push(context),
    );
  }
}

class _ActiveDownloadTile extends StatelessWidget {
  const _ActiveDownloadTile({
    required this.seriesTitle,
    required this.chapterName,
    required this.progress,
    this.sourceName,
    this.downloadedChapters = 0,
    this.totalChapters,
    this.onTap,
  });

  final String seriesTitle;
  final String chapterName;
  final String? sourceName;
  final int downloadedChapters;
  final int? totalChapters;
  final double? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final percent = progress == null
        ? 0
        : activeDownloadPercent(progress!);
    final source = sourceName?.trim();
    final total = totalChapters;
    final chapterProgress = total != null && total > 0
        ? '${context.l10n.downloaded}: $downloadedChapters/$total '
              '(${((downloadedChapters / total) * 100).round().clamp(0, 100)}%)'
        : null;
    return ListTile(
      leading: const Icon(FluentIcons.arrow_download_24_regular),
      title: Text(seriesTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(chapterName, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (source != null && source.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              '${context.l10n.source}: $source',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodySmall?.copyWith(
                color: context.theme.colorScheme.primary,
              ),
            ),
          ],
          if (chapterProgress != null) ...[
            const SizedBox(height: 2),
            Text(
              chapterProgress,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodySmall?.copyWith(
                color: context.theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 6),
          LinearProgressIndicator(minHeight: 4, value: progress),
        ],
      ),
      trailing: Text('$percent%', style: context.textTheme.titleSmall),
      onTap: onTap,
    );
  }
}
