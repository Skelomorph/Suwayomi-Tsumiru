// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:gql/ast.dart';
import 'package:graphql/client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../global_providers/global_providers.dart';
import '../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../account/data/account_permission.dart';
import '../../../auth/data/auth_credentials_store.dart';
import '../../../offline/data/offline_download_permission.dart';
import '../../domain/downloads/downloads_model.dart';
import '../../domain/downloads/graphql/__generated__/fragment.graphql.dart';
import '../../domain/downloads_queue/downloads_queue_model.dart';
import './graphql/__generated__/query.graphql.dart';

part 'downloads_repository.g.dart';

@visibleForTesting
DownloadQueueSummaryData parseDownloadQueueSummary(Map<String, dynamic> map) {
  final activeRaw = map['active'];
  final active = <DownloadDto>[];
  final activeChapterTotals = <int, int>{};
  if (activeRaw is List) {
    for (final item in activeRaw) {
      if (item is Map) {
        final itemMap = Map<String, dynamic>.from(item);
        final download = Fragment$DownloadDto.fromJson(itemMap);
        active.add(download);
        final manga = itemMap['manga'];
        if (manga is Map) {
          final chapters = manga['chapters'];
          final total = chapters is Map
              ? (chapters['totalCount'] as num?)?.toInt()
              : null;
          if (total != null && total > 0) {
            activeChapterTotals[download.manga.id] = total;
          }
        }
      }
    }
  }
  final paused = <PausedSourceSummary>[];
  final pausedRaw = map['pausedSources'];
  if (pausedRaw is List) {
    for (final item in pausedRaw) {
      if (item is Map) {
        final p = Map<String, dynamic>.from(item);
        paused.add(
          PausedSourceSummary(
            sourceId: p['sourceId']?.toString() ?? '',
            sourceName: p['sourceName'] as String?,
            pausedAt: p['pausedAt']?.toString() ?? '',
            pausedUntil: p['pausedUntil']?.toString() ?? '',
            pendingCount: (p['pendingCount'] as num?)?.toInt() ?? 0,
            setBy: p['setBy'] as String?,
            reason: p['reason'] as String?,
          ),
        );
      }
    }
  }
  final parked = <ParkedSourceSummary>[];
  final parkedRaw = map['parkedSources'];
  if (parkedRaw is List) {
    for (final item in parkedRaw) {
      if (item is Map) {
        final p = Map<String, dynamic>.from(item);
        parked.add(
          ParkedSourceSummary(
            sourceId: p['sourceId']?.toString() ?? '',
            sourceName: p['sourceName'] as String?,
            status: (p['status'] as num?)?.toInt() ?? 0,
            kind: p['kind'] as String?,
            errorCode: p['errorCode'] as String?,
            message: p['message'] as String?,
            until: p['until']?.toString() ?? '',
            untilMs: int.tryParse(p['untilMs']?.toString() ?? '') ?? 0,
          ),
        );
      }
    }
  }
  return DownloadQueueSummaryData(
    state: fromJson$Enum$DownloaderState(map['state'] as String),
    totalCount: (map['totalCount'] as num?)?.toInt() ?? active.length,
    active: active,
    pendingCount: (map['pendingCount'] as num?)?.toInt() ?? 0,
    pausedSources: paused,
    parkedSources: parked,
    activeChapterTotals: activeChapterTotals,
  );
}

class DownloadsRepository {
  DownloadsRepository(
    this.client,
    this.subscriptionClient, {
    required this.permissions,
    this.verifyBeforeEnqueue,
  });
  final AccountPermissionGuard permissions;
  final Future<void> Function()? verifyBeforeEnqueue;

  final GraphQLClient client;
  final GraphQLClient subscriptionClient;
  Future<void> startDownloads() => permissions.run(
    Enum$UserPermission.DOWNLOAD_CHAPTERS,
    () => client
        .mutate$StartDownloader(
          Options$Mutation$StartDownloader(
            variables: Variables$Mutation$StartDownloader(
              input: Input$StartDownloaderInput(),
            ),
          ),
        )
        .getData((data) {}),
  );

  Future<void> stopDownloads() => permissions.run(
    Enum$UserPermission.DOWNLOAD_CHAPTERS,
    () => client
        .mutate$StopDownloader(
          Options$Mutation$StopDownloader(
            variables: Variables$Mutation$StopDownloader(
              input: Input$StopDownloaderInput(),
            ),
          ),
        )
        .getData((data) {}),
  );
  Future<void> clearDownloads() => permissions.run(
    Enum$UserPermission.DOWNLOAD_CHAPTERS,
    () => client
        .mutate$ClearDownloader(
          Options$Mutation$ClearDownloader(
            variables: Variables$Mutation$ClearDownloader(
              input: Input$ClearDownloaderInput(),
            ),
          ),
        )
        .getData((data) {}),
  );

  Future<void> addChaptersBatchToDownloadQueue(List<int> chapterIds) async {
    await verifyBeforeEnqueue?.call();
    return permissions.run(
      Enum$UserPermission.DOWNLOAD_CHAPTERS,
      () => client
          .mutate$EnqueueChapterDownloads(
            Options$Mutation$EnqueueChapterDownloads(
              variables: Variables$Mutation$EnqueueChapterDownloads(
                input: Input$EnqueueChapterDownloadsInput(ids: chapterIds),
              ),
            ),
          )
          .then((response) {
            if (response.result?.enqueueChapterDownloads == null) {
              throw StateError(
                'The server did not accept the download request',
              );
            }
          }),
    );
  }

  Future<void> removeChapterFromDownloadQueue(int chapterId) => permissions.run(
    Enum$UserPermission.DOWNLOAD_CHAPTERS,
    () => client
        .mutate$DequeueChapterDownloads(
          Options$Mutation$DequeueChapterDownloads(
            variables: Variables$Mutation$DequeueChapterDownloads(
              input: Input$DequeueChapterDownloadInput(id: chapterId),
            ),
          ),
        )
        .getData((data) {}),
  );

  Future<DownloadStatusDto?> reorderDownload(int chapterId, int to) =>
      permissions.run(
        Enum$UserPermission.DOWNLOAD_CHAPTERS,
        () => client
            .mutate$ReorderChapterDownload(
              Options$Mutation$ReorderChapterDownload(
                variables: Variables$Mutation$ReorderChapterDownload(
                  input: Input$ReorderChapterDownloadInput(
                    chapterId: chapterId,
                    to: to,
                  ),
                ),
              ),
            )
            .getData((data) => data.reorderChapterDownload?.downloadStatus),
      );

  Stream<DownloadUpdatesDto?> downloadStatusSubscription() => subscriptionClient
      .subscribe$DownloadStatusChanged(
        Options$Subscription$DownloadStatusChanged(
          variables: Variables$Subscription$DownloadStatusChanged(
            input: Input$DownloadChangedInput(maxUpdates: 150),
          ),
        ),
      )
      .getData((data) => data.downloadStatusChanged);

  Future<DownloadStatusDto?> getDownloadStatus() =>
      client.query$GetDownloadStatus().getData((data) => data.downloadStatus);

  static final _queueSummaryWithParkedDocument = gql(r'''
    query GetDownloadQueueSummary {
      downloadQueueSummary {
        state
        totalCount
        pendingCount
        pausedSources {
          sourceId
          sourceName
          pausedAt
          pausedUntil
          pendingCount
          setBy
          reason
          __typename
        }
        parkedSources {
          sourceId
          sourceName
          status
          kind
          errorCode
          message
          until
          untilMs
          __typename
        }
        active {
          chapter {
            id
            name
            sourceOrder
            pageCount
            user { isDownloaded __typename }
            __typename
          }
          manga {
            id
            title
            thumbnailUrl
            user { downloadCount inLibrary __typename }
            chapters { totalCount __typename }
            source { id name __typename }
            __typename
          }
          progress
          state
          tries
          position
          errorMessage
          errorCode
          __typename
        }
        __typename
      }
    }
  ''');

  /// Legacy summary query kept as fallback for servers before parkedSources existed.
  static final _queueSummaryDocument = gql(r'''
    query GetDownloadQueueSummary {
      downloadQueueSummary {
        state
        totalCount
        pendingCount
        pausedSources {
          sourceId
          sourceName
          pausedAt
          pausedUntil
          pendingCount
          setBy
          reason
          __typename
        }
        active {
          chapter {
            id
            name
            sourceOrder
            pageCount
            user { isDownloaded __typename }
            __typename
          }
          manga {
            id
            title
            thumbnailUrl
            user { downloadCount inLibrary __typename }
            chapters { totalCount __typename }
            source { id name __typename }
            __typename
          }
          progress
          state
          tries
          position
          errorMessage
          errorCode
          __typename
        }
        __typename
      }
    }
  ''');

  bool _useParkedSummary = true;

  /// Lightweight active queue summary for newer servers; returns null when the
  /// server predates the query so callers can fall back to the full queue.
  Future<DownloadQueueSummaryData?> getDownloadQueueSummary() async {
    if (_useParkedSummary) {
      final withParked = await _fetchQueueSummary(
        _queueSummaryWithParkedDocument,
      );
      if (withParked.data != null) return withParked.data;
      // Only an old server that rejects the parkedSources field disables the
      // richer query. Transient network/parse failures must retry it next poll,
      // otherwise Blocked sources disappear for the rest of the session.
      if (withParked.unsupported) _useParkedSummary = false;
    }
    final legacy = await _fetchQueueSummary(_queueSummaryDocument);
    return legacy.data;
  }

  Future<({DownloadQueueSummaryData? data, bool unsupported})>
  _fetchQueueSummary(DocumentNode document) async {
    try {
      final result = await client.query(QueryOptions(document: document));
      final raw = result.data?['downloadQueueSummary'];
      if (raw is! Map) {
        final exception = result.exception;
        final unsupported =
            exception is OperationException &&
            exception.graphqlErrors.any(
              (error) =>
                  error.message.contains('parkedSources') ||
                  error.message.contains('Cannot query field'),
            );
        return (data: null, unsupported: unsupported);
      }
      return (
        data: parseDownloadQueueSummary(Map<String, dynamic>.from(raw)),
        unsupported: false,
      );
    } catch (_) {
      return (data: null, unsupported: false);
    }
  }

  static final _pauseSourceDocument = gql(r'''
    mutation PauseDownloadSource($sourceId: String!, $durationDays: Int!, $reason: String) {
      pauseDownloadSource(input: { sourceId: $sourceId, durationDays: $durationDays, reason: $reason }) {
        sourceId
        pausedUntil
        pendingCount
      }
    }
  ''');

  Future<void> pauseDownloadSource({
    required String sourceId,
    required int durationDays,
    String? reason,
  }) => permissions.run(Enum$UserPermission.DOWNLOAD_CHAPTERS, () async {
    final result = await client.mutate(
      MutationOptions(
        document: _pauseSourceDocument,
        variables: {
          'sourceId': sourceId,
          'durationDays': durationDays,
          'reason': reason,
        },
      ),
    );
    if (result.hasException) throw result.exception!;
  });

  static final _resumeSourceDocument = gql(r'''
    mutation ResumeDownloadSource($sourceId: String!) {
      resumeDownloadSource(input: { sourceId: $sourceId }) {
        sourceId
        resumedCount
      }
    }
  ''');

  Future<void> resumeDownloadSource(String sourceId) =>
      permissions.run(Enum$UserPermission.DOWNLOAD_CHAPTERS, () async {
        final result = await client.mutate(
          MutationOptions(
            document: _resumeSourceDocument,
            variables: {'sourceId': sourceId},
          ),
        );
        if (result.hasException) throw result.exception!;
      });

  static final _retryChapterDocument = gql(r'''
    mutation RetryDownloadChapter($chapterId: Int!) {
      retryDownloadChapter(input: { chapterId: $chapterId }) {
        ok
      }
    }
  ''');

  Future<bool> retryDownloadChapter(int chapterId) =>
      permissions.run(Enum$UserPermission.DOWNLOAD_CHAPTERS, () async {
        final result = await client.mutate(
          MutationOptions(
            document: _retryChapterDocument,
            variables: {'chapterId': chapterId},
          ),
        );
        if (result.hasException) throw result.exception!;
        final payload = result.data?['retryDownloadChapter'];
        return payload is Map && payload['ok'] == true;
      });
  Future<Set<int>> getWaitingChapterIds() async {
    final ids = await client.query$GetDownloadQueueState().getData(
      (data) => {
        for (final item in data.downloadStatus.queue)
          if (item.state != Enum$DownloadState.ERROR) item.chapter.id,
      },
    );
    return ids ?? (throw StateError('The server did not return the queue'));
  }

}

Future<void> cancelQueuedDownloadsForManga(
  GraphQLClient client,
  int mangaId,
) async {
  final queue = await client
      .query$GetDownloadStatus()
      .getData((data) => data.downloadStatus.queue);
  final ids = <int>[
    for (final item in queue ?? const [])
      if (item.manga.id == mangaId &&
          (item.state == Enum$DownloadState.QUEUED ||
              item.state == Enum$DownloadState.ERROR))
        item.chapter.id,
  ];
  if (ids.isEmpty) return;
  await client
      .mutate$DequeueChapterDownloadsBatch(
        Options$Mutation$DequeueChapterDownloadsBatch(
          variables: Variables$Mutation$DequeueChapterDownloadsBatch(
            input: Input$DequeueChapterDownloadsInput(ids: ids),
          ),
        ),
      )
      .getData((data) {});
}

@riverpod
DownloadsRepository downloadsRepository(Ref ref) {
  final current = watchAuthSession(ref);
  final read = ref.container.read;
  return DownloadsRepository(
    ref.watch(graphQlClientProvider),
    ref.watch(graphQlSubscriptionClientProvider),
    permissions: ref.watch(accountPermissionGuardProvider),
    verifyBeforeEnqueue: () async {
      if (!current()) throw StateError('Authentication session changed');
      await verifyDownloadPermission(read);
      if (!current()) throw StateError('Authentication session changed');
    },
  );
}
