import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/emoticons.dart';
import '../../../../../widgets/fluent_expansion_tile.dart';
import '../../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../../../widgets/selection_action_bar.dart';
import '../../../../account/data/account_providers.dart';
import '../../../../browse_center/presentation/source/controller/source_controller.dart';
import '../../../../settings/data/mod_server_api.dart';
import '../../../data/downloads/downloads_repository.dart';
import '../../../domain/downloads/downloads_model.dart';
import '../../../domain/downloads_queue/downloads_queue_model.dart';
import '../controller/downloads_controller.dart';
import 'active_downloads_body.dart';
import 'download_progress_list_tile.dart';
import 'only_my_downloads.dart';

class ServerDownloadsBody extends HookConsumerWidget {
  const ServerDownloadsBody({
    super.key,
    required this.downloadsChapterIds,
    required this.queueStatus,
    required this.toast,
  });

  final List<int> downloadsChapterIds;

  /// Use the queue query because mass enqueue can silence the live feed for minutes.
  final AsyncValue<DownloadStatusDto?> queueStatus;

  final Toast? toast;

  Widget _header(
    BuildContext context,
    bool canDownload,
    bool manageAll,
    int downloadsCount,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!canDownload)
        ListTile(subtitle: Text(context.l10n.accountPermissionDenied)),
      ListTile(
        dense: true,
        leading: const Icon(FluentIcons.arrow_download_24_regular),
        title: Text(context.l10n.downloadsQueue),
        trailing: Text("$downloadsCount"),
      ),
      if (manageAll) const OnlyMyDownloadsTile(),
    ],
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(settledAccountAccessProvider);
    final canDownload = access.allows(Enum$UserPermission.DOWNLOAD_CHAPTERS);
    final onlyMine = ref.watch(onlyMyDownloadsProvider).ifNull();
    final visibility = ref.watch(downloadsVisibilityProvider);
    // Single-user servers have no accounts to tell apart; they manage everything.
    final manageAll = visibility.manageAll;
    final mineIds = visibility.mineIds;
    final mineSet = mineIds.toSet();
    final foreignIds = [
      for (final id in downloadsChapterIds)
        if (!mineSet.contains(id)) id,
    ];
    final grouped = manageAll && onlyMine && foreignIds.isNotBlank;
    final visibleIds = visibility.visibleIds;
    final desktop = context.usesDesktopShell;
    final selection = useState<Set<int>>({});
    final foreignExpanded = useState(false);
    final queuedExpanded = useState(false);
    final failedExpanded = useState(false);
    final parkedExpanded = useState(false);
    final expandedSources = useState<Set<String?>>({});
    final anchor = useRef<int?>(null);
    final retrying = useState(false);
    final map = ref.watch(downloadsMapProvider);
    final summary = ref.watch(activeServerQueueSummaryProvider).value;
    final activeChapterTotals =
        summary?.activeChapterTotals ?? const <int, int>{};
    final pausedSources = summary?.pausedSources ?? const <PausedSourceSummary>[];
    final parkedSources = summary?.parkedSources ?? const <ParkedSourceSummary>[];
    final sourceStates = useState<List<Map<String, Object?>>>(const []);
    useEffect(() {
      if (!parkedExpanded.value || parkedSources.isEmpty) return null;
      fetchModSourceStates(ref).then((list) {
        if (list != null) sourceStates.value = list;
      });
      return null;
    }, [parkedExpanded.value, parkedSources.length]);
    Map<String, Object?>? sourceDetail(String sourceId) {
      for (final state in sourceStates.value) {
        if (state['sourceId'] == sourceId) return state;
      }
      return null;
    }
    final pausedById = {
      for (final source in pausedSources) source.sourceId: source,
    };
    final supportsSourcePause = summary != null;
    final sources = (desktop || queuedExpanded.value)
        ? ref.watch(sourceListProvider).value
        : null;
    String sourceLabel(String? sourceId) =>
        sources?.where((source) => source.id == sourceId).firstOrNull?.name ??
        context.l10n.unknownSource;
    Future<void> pauseSource(String? sourceId, int days) async {
      if (sourceId == null) return;
      final label = pausedById[sourceId]?.displayName ?? sourceLabel(sourceId);
      final message = context.l10n.downloadsSourcePaused(label, days);
      try {
        await ref
            .read(downloadsRepositoryProvider)
            .pauseDownloadSource(sourceId: sourceId, durationDays: days);
        ref.invalidate(activeServerQueueSummaryProvider);
        toast?.show(message);
      } catch (error) {
        toast?.showError('$error');
      }
    }

    Future<void> resumeSource(String sourceId) async {
      final label = pausedById[sourceId]?.displayName ?? sourceLabel(sourceId);
      final message = context.l10n.downloadsSourceResumed(label);
      try {
        await ref
            .read(downloadsRepositoryProvider)
            .resumeDownloadSource(sourceId);
        ref.invalidate(activeServerQueueSummaryProvider);
        toast?.show(message);
      } catch (error) {
        toast?.showError('$error');
      }
    }

    Future<void> retryAllFailed(List<int> ids) async {
      if (ids.isEmpty || retrying.value) return;
      final l10n = context.l10n;
      retrying.value = true;
      var retried = 0;
      try {
        final repo = ref.read(downloadsRepositoryProvider);
        for (final id in ids) {
          try {
            if (await repo.retryDownloadChapter(id)) retried++;
          } catch (_) {}
        }
        ref.invalidate(activeServerQueueSummaryProvider);
        ref.invalidate(downloadStatusProvider);
        ref.invalidate(downloadUpdatesProvider);
        toast?.show(l10n.downloadsRetriedCount(retried));
      } finally {
        retrying.value = false;
      }
    }

    String formatPausedUntil(String iso) {
      final d = DateTime.tryParse(iso)?.toLocal();
      if (d == null) return iso;
      String two(int v) => v.toString().padLeft(2, '0');
      return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
    }

    Widget pauseMenuButton(String? sourceId) {
      if (!canDownload || sourceId == null || !supportsSourcePause) {
        return const SizedBox.shrink();
      }
      final paused = pausedById.containsKey(sourceId);
      return PopupMenuButton<int>(
        icon: const Icon(FluentIcons.more_vertical_24_regular, size: 20),
        tooltip: context.l10n.downloadsPauseSource,
        onSelected: (days) {
          if (days < 0) {
            resumeSource(sourceId);
          } else {
            pauseSource(sourceId, days);
          }
        },
        itemBuilder: (context) => [
          for (final days in const [1, 3, 5, 7])
            PopupMenuItem(
              value: days,
              child: Text(context.l10n.downloadsPauseSourceFor(days)),
            ),
          if (paused)
            PopupMenuItem(
              value: -1,
              child: Text(context.l10n.downloadsResumeSourceNow),
            ),
        ],
      );
    }

    Widget pausedSourceTile(PausedSourceSummary source) => ListTile(
      dense: true,
      leading: const Icon(FluentIcons.pause_24_regular),
      title: Text(source.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${context.l10n.downloadsPausedUntil(formatPausedUntil(source.pausedUntil))}'
        ' · ${context.l10n.downloadsPendingCount(source.pendingCount)}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: TextButton(
        onPressed: canDownload ? () => resumeSource(source.sourceId) : null,
        child: Text(context.l10n.downloadsResumeSourceNow),
      ),
    );

    Future<void> retryParkedSource(String sourceId, {required bool skip}) async {
      final ok = await retryModSource(ref, sourceId, skipFailing: skip);
      if (!ok) {
        toast?.showError('Could not clear source park (admin account required?)');
        return;
      }
      final list = await fetchModSourceStates(ref);
      if (list != null) sourceStates.value = list;
      ref.invalidate(activeServerQueueSummaryProvider);
      toast?.show(
        skip
            ? 'Skipped failing chapter; source park cleared'
            : 'Source park cleared; retrying source',
      );
    }

    void showSourceDetails(
      ParkedSourceSummary source,
      Map<String, Object?> detail,
    ) {
      final chapterId = detail['parkChapterId'];
      final mangaId = detail['parkMangaId'];
      final stage = detail['parkStage'];
      final exception = detail['parkException'];
      final rootCause = detail['parkRootCause'];
      final stackTop = detail['parkStackTop'];
      final lines = <String>[
        if (detail['parkKind'] != null) 'Kind: ${detail['parkKind']}',
        if (detail['parkStatus'] != null) 'HTTP status: ${detail['parkStatus']}',
        if (detail['parkFailures'] != null) 'Failures: ${detail['parkFailures']}',
        if (chapterId != null)
          'Failing chapter: $chapterId'
              '${mangaId != null ? ' (manga $mangaId)' : ''}'
              '${stage != null ? ' - $stage' : ''}',
        if (exception != null) 'Error: $exception',
        if (rootCause != null && rootCause != exception) 'Root cause: $rootCause',
        if (detail['parkMessage'] != null) 'Message: ${detail['parkMessage']}',
        if (stackTop != null && '$stackTop'.isNotEmpty) '\nStack (top):\n$stackTop',
      ];
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(source.displayName),
          content: SingleChildScrollView(child: SelectableText(lines.join('\n'))),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }

    Widget parkedSourceTile(ParkedSourceSummary source) {
      final message = source.message?.trim();
      final detail = sourceDetail(source.sourceId);
      final chapterId = detail?['parkChapterId'];
      final mangaId = detail?['parkMangaId'];
      final stage = detail?['parkStage'];
      final rootCause = detail?['parkRootCause'];
      final exception = detail?['parkException'];
      final failures = detail?['parkFailures'];
      final lines = <String>[
        if (message != null && message.isNotEmpty)
          message
        else
          context.l10n.downloadsPausedUntil(formatPausedUntil(source.until)),
        if (rootCause != null && '$rootCause'.isNotEmpty && rootCause != exception)
          'Cause: $rootCause',
        if (chapterId != null)
          'Failing chapter: $chapterId'
              '${mangaId != null ? ' (manga $mangaId)' : ''}'
              '${stage != null ? ' - $stage' : ''}',
        if (failures != null) 'Failures: $failures',
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            dense: true,
            leading: Icon(
              FluentIcons.warning_24_regular,
              color: context.theme.colorScheme.error,
            ),
            title: Text(
              source.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              lines.join('\n'),
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: detail != null
                ? IconButton(
                    tooltip: 'Diagnostics',
                    icon: const Icon(FluentIcons.info_24_regular),
                    onPressed: () => showSourceDetails(source, detail),
                  )
                : null,
          ),
          Padding(
            padding: const EdgeInsets.only(left: 24, right: 8, bottom: 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  onPressed: canDownload
                      ? () => retryParkedSource(source.sourceId, skip: false)
                      : null,
                  icon: const Icon(FluentIcons.replay_24_regular, size: 16),
                  label: const Text('Clear park & retry'),
                ),
                if (chapterId != null)
                  OutlinedButton.icon(
                    onPressed: canDownload
                        ? () => retryParkedSource(source.sourceId, skip: true)
                        : null,
                    icon: const Icon(FluentIcons.play_24_regular, size: 16),
                    label: const Text('Skip chapter & retry'),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    Widget blockedSourcesSection() => parkedSources.isEmpty
        ? const SizedBox.shrink()
        : FluentExpansionTile(
            initiallyExpanded: parkedExpanded.value,
            onExpansionChanged: (expanded) =>
                parkedExpanded.value = expanded,
            dense: true,
            title: Row(
              children: [
                Icon(
                  FluentIcons.warning_24_regular,
                  color: context.theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${context.l10n.downloadsBlockedSources} '
                    '(${parkedSources.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            children: [
              for (final source in parkedSources) parkedSourceTile(source),
            ],
          );
    final selectableIds = grouped && !foreignExpanded.value
        ? mineIds
        : visibleIds;
    final liveIds = selectableIds.toSet();
    final selectedIds = selectableIds.where(selection.value.contains).toList();
    final selecting = selectedIds.isNotEmpty;
    final selectionFocus = useFocusNode();
    usePruneSelection(selection, liveIds, context);
    useEffect(() {
      if (selecting) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) selectionFocus.requestFocus();
        });
      }
      return null;
    }, [selecting]);
    final displayIds = <int>[];
    void clear() => selection.value = {};
    void toggle(int id) {
      final next = {...selection.value};
      if (desktop &&
          HardwareKeyboard.instance.isShiftPressed &&
          anchor.value != null &&
          displayIds.contains(anchor.value)) {
        final start = displayIds.indexOf(anchor.value!);
        final end = displayIds.indexOf(id);
        next.addAll(
          displayIds.sublist(
            start < end ? start : end,
            (start > end ? start : end) + 1,
          ),
        );
      } else {
        if (!next.add(id)) next.remove(id);
        anchor.value = id;
      }
      selection.value = next;
    }

    Widget queueTile(
      int id,
      int dragIndex, {
      bool reorderable = true,
    }) => DownloadProgressListTile(
      key: ValueKey('$id'),
      chapterId: id,
      toast: toast,
      index: downloadsChapterIds.indexOf(id),
      dragIndex: dragIndex,
      downloadsCount: downloadsChapterIds.length,
      chapterTotal: activeChapterTotals[map[id]?.manga.id],
      reorderable: reorderable,
      selecting: selecting,
      selected: selection.value.contains(id),
      onSelect: () => toggle(id),
      onTap: () {
        if (selecting ||
            (desktop && AppUtils.isMultiSelectPressed())) {
          toggle(id);
        } else {
          final mangaId = ref.read(downloadsFromIdProvider(id))?.manga.id;
          if (mangaId != null) MangaRoute(mangaId: mangaId).push(context);
        }
      },
    );
    void reorderInGroup(List<int> ids, int oldIndex, int newIndex) {
      final target = newIndex >= ids.length
          ? downloadsChapterIds.length
          : downloadsChapterIds.indexOf(ids[newIndex]);
      ref.read(downloadsMapProvider.notifier).reorder(ids[oldIndex], target);
    }
    final primaryIds = grouped ? mineIds : visibleIds;
    final failedIds = <int>[
      for (final id in primaryIds)
        if (_isFailedOrStuckDownload(map[id])) id,
    ];
    final failedSet = failedIds.toSet();
    Widget failedRow() => failedIds.isEmpty
        ? const SizedBox.shrink()
        : FluentExpansionTile(
            initiallyExpanded: failedExpanded.value,
            onExpansionChanged: (expanded) =>
                failedExpanded.value = expanded,
            dense: true,
            title: Row(
              children: [
                Icon(
                  FluentIcons.error_circle_24_regular,
                  color: context.theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.downloadsFailedOrStuck(failedIds.length),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: canDownload && !retrying.value
                      ? () => retryAllFailed(failedIds)
                      : null,
                  child: Text(context.l10n.retryAll),
                ),
              ],
            ),
            children: [
              for (final id in failedIds)
                queueTile(
                  id,
                  downloadsChapterIds.indexOf(id),
                  reorderable: false,
                ),
            ],
          );
    final activeIds = [
      for (final id in primaryIds)
        if (map[id]?.state == DownloadState.DOWNLOADING) id,
    ];
    final queuedIds = [
      for (final id in primaryIds)
        if (map[id]?.state != DownloadState.DOWNLOADING &&
            !failedSet.contains(id))
          id,
    ];
    Widget desktopGroupList(List<int> ids) => ReorderableListView.builder(
      buildDefaultDragHandles: false,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: ids.length,
      itemBuilder: (context, index) => queueTile(ids[index], index),
      onReorderItem: !canDownload || selecting
          ? (_, _) {}
          : (oldIndex, newIndex) => reorderInGroup(ids, oldIndex, newIndex),
    );
    final leading = <Widget>[
      IconButton(
        tooltip: context.l10n.cancel,
        onPressed: clear,
        icon: const Icon(Icons.close),
      ),
      Text(
        context.l10n.numSelected(selectedIds.length),
        style: context.textTheme.titleSmall,
      ),
    ];
    final actions = <Widget>[
      IconButton(
        tooltip: context.l10n.selectAll,
        icon: const Icon(Icons.select_all),
        onPressed: () => selection.value = liveIds,
      ),
      for (final toTop in [true, false])
        if (desktop)
          TextButton.icon(
            icon: Icon(
              toTop
                  ? FluentIcons.arrow_up_24_regular
                  : FluentIcons.arrow_down_24_regular,
            ),
            label: Text(
              toTop ? context.l10n.moveToTop : context.l10n.moveToBottom,
            ),
            onPressed: canDownload
                ? () => ref
                      .read(downloadsMapProvider.notifier)
                      .moveChapters(selectedIds, toTop: toTop)
                : null,
          )
        else
          IconButton(
            tooltip: toTop ? context.l10n.moveToTop : context.l10n.moveToBottom,
            icon: Icon(
              toTop
                  ? FluentIcons.arrow_up_24_regular
                  : FluentIcons.arrow_down_24_regular,
            ),
            onPressed: canDownload
                ? () => ref
                      .read(downloadsMapProvider.notifier)
                      .moveChapters(selectedIds, toTop: toTop)
                : null,
          ),
      TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: context.theme.colorScheme.error,
        ),
        icon: const Icon(Icons.close),
        label: Text(context.l10n.cancel),
        onPressed: !canDownload
            ? null
            : () async {
                if (selectedIds.length > 1) {
                  if (!await confirmAction(
                        context,
                        title: context.l10n.cancelDownloadsTitle(
                          selectedIds.length,
                        ),
                        message: context.l10n.cancelDownloadsMessage,
                        action: context.l10n.cancelDownloads,
                      ) ||
                      !context.mounted) {
                    return;
                  }
                }
                final message = context.l10n.stillRequestedByAnotherAccount;
                final result = await AsyncValue.guard(
                  () => ref
                      .read(downloadsMapProvider.notifier)
                      .cancelQueuedChapters(selectedIds),
                );
                result.showToastOnError(toast);
                if ((result.value ?? const <int>{}).isNotEmpty) {
                  toast?.show(message);
                }
                clear();
              },
      ),
    ];
    Map<String?, List<int>> groupBySource(List<int> ids) {
      final groups = <String?, List<int>>{};
      for (final id in ids) {
        groups.putIfAbsent(map[id]?.manga.source?.id, () => []).add(id);
      }
      return groups;
    }
    final queuedGroups = groupBySource(queuedIds);

    Widget desktopGroups(List<int> ids) {
      final groups = groupBySource(ids);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final group in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 8)
                  .onDesktopPageLine(context),
              child: Row(
                children: [
                  Text(
                    sourceLabel(group.key),
                    style: context.textTheme.titleSmall,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${group.value.length}',
                    style: TextStyle(
                      color: context.theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            desktopGroupList(group.value),
          ],
        ],
      );
    }

    if (desktop) {
      for (final ids in [
        grouped ? mineIds : visibleIds,
        if (grouped && foreignExpanded.value) foreignIds,
      ]) {
        displayIds.addAll(
          groupBySource(ids).values.expand((group) => group),
        );
      }
    } else {
      displayIds.addAll(
        grouped
            ? [...mineIds, if (foreignExpanded.value) ...foreignIds]
            : visibleIds,
      );
    }
    final body = queueStatus.showUiWhenData(
      context,
      (data) {
        if (data == null) {
          return Emoticons(title: context.l10n.errorSomethingWentWrong);
        } else if (visibleIds.isBlank &&
            pausedSources.isEmpty &&
            parkedSources.isEmpty) {
          return Emoticons(title: context.l10n.noDownloads);
        } else {
          final downloadsCount = (manageAll
                  ? downloadsChapterIds.length
                  : visibleIds.length)
              .getValueOnNullOrNegative();
          Future<void> onRefresh() => ref.refresh(downloadStatusProvider.future);
          if (desktop) {
            return DesktopCentredColumn(
              child: RefreshIndicator(
                onRefresh: onRefresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(0, 8, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!canDownload)
                        ListTile(
                          subtitle: Text(context.l10n.accountPermissionDenied),
                        ),
                      if (selecting)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [...leading, ...actions]),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ).onDesktopPageLine(context),
                          child: Row(
                            children: [
                              Text(
                                context.l10n.downloadsQueue,
                                style: context.textTheme.titleMedium,
                              ),
                              const SizedBox(width: 8),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: context
                                      .theme
                                      .colorScheme
                                      .secondaryContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 1,
                                  ),
                                  child: Text(
                                    '$downloadsCount',
                                    style: context.textTheme.labelSmall,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (manageAll) const OnlyMyDownloadsTile(),
                      failedRow(),
                      if (pausedSources.isNotEmpty) ...[
                        _QueueSectionLabel(
                          title: context.l10n.downloadsPausedSources,
                          count: pausedSources.length,
                        ),
                        for (final source in pausedSources) pausedSourceTile(source),
                      ],
                      if (parkedSources.isNotEmpty) blockedSourcesSection(),
                      if (activeIds.isNotEmpty) ...[
                        _QueueSectionLabel(
                          title: context.l10n.downloading,
                          count: activeIds.length,
                        ),
                        for (final id in activeIds)
                          queueTile(
                            id,
                            downloadsChapterIds.indexOf(id),
                            reorderable: false,
                          ),
                      ],
                      if (queuedIds.isNotEmpty)
                        FluentExpansionTile(
                          initiallyExpanded: queuedExpanded.value,
                          onExpansionChanged: (expanded) =>
                              queuedExpanded.value = expanded,
                          title: Text(
                            '${context.l10n.queued} (${queuedIds.length})',
                          ),
                          children: [
                            for (final group in queuedGroups.entries)
                              FluentExpansionTile(
                                key: ValueKey('desktop-source-${group.key}'),
                                initiallyExpanded: expandedSources.value
                                    .contains(group.key),
                                onExpansionChanged: (expanded) {
                                  final next = {...expandedSources.value};
                                  if (expanded) {
                                    next.add(group.key);
                                  } else {
                                    next.remove(group.key);
                                  }
                                  expandedSources.value = next;
                                },
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        sourceLabel(group.key),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      '${group.value.length}',
                                      style: TextStyle(
                                        color: context
                                            .theme
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                    ),
                                    pauseMenuButton(group.key),
                                  ],
                                ),
                                children: [desktopGroupList(group.value)],
                              ),
                          ],
                        ),
                      if (grouped)
                        FluentExpansionTile(
                          initiallyExpanded: foreignExpanded.value,
                          onExpansionChanged: (expanded) =>
                              foreignExpanded.value = expanded,
                          title: Text(
                            '${context.l10n.notInYourLibrary} '
                            '(${foreignIds.length})',
                          ),
                          children: [desktopGroups(foreignIds)],
                        ),
                    ],
                  ),
                ),
              ),
            );
          }
          final slivers = <Widget>[
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context, canDownload, manageAll, downloadsCount),
                  failedRow(),
                  const Divider(height: 1),
                ],
              ),
            ),
            if (pausedSources.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _QueueSectionLabel(
                  title: context.l10n.downloadsPausedSources,
                  count: pausedSources.length,
                ),
              ),
              SliverList.builder(
                itemCount: pausedSources.length,
                itemBuilder: (context, index) =>
                    pausedSourceTile(pausedSources[index]),
              ),
            ],
            if (parkedSources.isNotEmpty)
              SliverToBoxAdapter(child: blockedSourcesSection()),
            if (activeIds.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _QueueSectionLabel(
                  title: context.l10n.downloading,
                  count: activeIds.length,
                ),
              ),
              SliverList.builder(
                itemCount: activeIds.length,
                itemBuilder: (context, index) => queueTile(
                  activeIds[index],
                  index,
                  reorderable: false,
                ),
              ),
            ],
            if (queuedIds.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: ListTile(
                  dense: true,
                  leading: const Icon(FluentIcons.clock_24_regular),
                  title: Text(
                    '${context.l10n.queued} (${queuedIds.length})',
                  ),
                  trailing: _ExpandChevron(expanded: queuedExpanded.value),
                  onTap: () => queuedExpanded.value = !queuedExpanded.value,
                ),
              ),
              if (queuedExpanded.value)
                for (final group in queuedGroups.entries) ...[
                  SliverToBoxAdapter(
                    child: _QueuedSourceHeader(
                      title: sourceLabel(group.key),
                      count: group.value.length,
                      expanded: expandedSources.value.contains(group.key),
                      menu: pauseMenuButton(group.key),
                      onTap: () {
                        final next = {...expandedSources.value};
                        if (!next.remove(group.key)) next.add(group.key);
                        expandedSources.value = next;
                      },
                    ),
                  ),
                  if (expandedSources.value.contains(group.key))
                    SliverReorderableList(
                      itemCount: group.value.length,
                      onReorderItem: !canDownload || selecting
                          ? (_, _) {}
                          : (oldIndex, newIndex) =>
                                reorderInGroup(group.value, oldIndex, newIndex),
                      itemBuilder: (context, index) =>
                          queueTile(group.value[index], index),
                    ),
                ],
            ],
            if (grouped && foreignIds.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: ListTile(
                  dense: true,
                  leading: const Icon(FluentIcons.library_24_regular),
                  title: Text(
                    '${context.l10n.notInYourLibrary} (${foreignIds.length})',
                  ),
                  trailing: _ExpandChevron(expanded: foreignExpanded.value),
                  onTap: () =>
                      foreignExpanded.value = !foreignExpanded.value,
                ),
              ),
              if (foreignExpanded.value)
                SliverList.builder(
                  itemCount: foreignIds.length,
                  itemBuilder: (context, index) =>
                      queueTile(foreignIds[index], index, reorderable: false),
                ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 88)),
          ];
          return RefreshIndicator(
            onRefresh: onRefresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: slivers,
            ),
          );
        }
      },
      refresh: () {
        ref.invalidate(downloadStatusProvider);
        ref.invalidate(downloadUpdatesProvider);
      },
      showGenericError: true,
    );
    final content = Stack(
      children: [
        body,
        if (selecting && !desktop)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SelectionActionBar(leading: leading, actions: actions),
          ),
      ],
    );
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) clear();
      },
      child: CallbackShortcuts(
        bindings: selecting
            ? {const SingleActivator(LogicalKeyboardKey.escape): clear}
            : const {},
        child: Focus(focusNode: selectionFocus, child: content),
      ),
    );
  }
}

bool _isFailedOrStuckDownload(DownloadDto? download) {
  if (download == null) return false;
  if (download.state == DownloadState.ERROR) return true;
  final code = download.errorCode?.trim();
  return code != null && code.isNotEmpty;
}

class _QueueSectionLabel extends StatelessWidget {
  const _QueueSectionLabel({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        '$title ($count)',
        style: context.textTheme.labelMedium?.copyWith(
          color: context.theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _ExpandChevron extends StatelessWidget {
  const _ExpandChevron({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return AnimatedRotation(
      turns: expanded ? 0.5 : 0,
      duration: context.reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      child: const Icon(FluentIcons.chevron_down_24_regular),
    );
  }
}

class _QueuedSourceHeader extends StatelessWidget {
  const _QueuedSourceHeader({
    required this.title,
    required this.count,
    required this.expanded,
    required this.onTap,
    this.menu,
  });

  final String title;
  final int count;
  final bool expanded;
  final VoidCallback onTap;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsetsDirectional.only(start: 32, end: 16),
      title: Row(
        children: [
          Expanded(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Text(
            '$count',
            style: context.textTheme.labelSmall?.copyWith(
              color: context.theme.colorScheme.onSurfaceVariant,
            ),
          ),
          ?menu,
          const SizedBox(width: 8),
          _ExpandChevron(expanded: expanded),
        ],
      ),
      onTap: onTap,
    );
  }
}
