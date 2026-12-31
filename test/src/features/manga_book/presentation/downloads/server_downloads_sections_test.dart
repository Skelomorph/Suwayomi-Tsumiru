// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: Server tab keeps active downloads visible and collapses queued
// chapters by default, with per-source collapsible groups.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/account/data/account_providers.dart';
import 'package:tsumiru/src/features/account/domain/account_access.dart';
import 'package:tsumiru/src/features/browse_center/domain/source/source_model.dart';
import 'package:tsumiru/src/features/browse_center/presentation/source/controller/source_controller.dart';
import 'package:tsumiru/src/features/manga_book/data/downloads/downloads_repository.dart';
import 'package:tsumiru/src/features/manga_book/domain/downloads/downloads_model.dart';
import 'package:tsumiru/src/features/manga_book/domain/downloads/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/domain/downloads_queue/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/presentation/downloads/controller/downloads_controller.dart';
import 'package:tsumiru/src/features/manga_book/presentation/downloads/widgets/active_downloads_body.dart';
import 'package:tsumiru/src/features/manga_book/presentation/downloads/widgets/server_downloads_body.dart';
import 'package:tsumiru/src/global_providers/global_providers.dart';
import 'package:tsumiru/src/l10n/generated/app_localizations.dart';

DownloadDto _download({
  required DownloadState state,
  required int chapterId,
  required String chapterName,
  required int mangaId,
  required String mangaTitle,
  String? sourceId,
  double progress = 0,
  String? errorMessage,
  String? errorCode,
  required int position,
}) => Fragment$DownloadDto(
  chapter: Fragment$DownloadDto$chapter(
    id: chapterId,
    name: chapterName,
    sourceOrder: 1,
    pageCount: 20,
    user: Fragment$DownloadDto$chapter$user(isDownloaded: false),
  ),
  manga: Fragment$DownloadDto$manga(
    id: mangaId,
    title: mangaTitle,
    user: Fragment$DownloadDto$manga$user(downloadCount: 0, inLibrary: true),
    source: sourceId == null
        ? null
        : Fragment$DownloadDto$manga$source(id: sourceId, name: 'MangaFire'),
  ),
  progress: progress,
  state: state,
  tries: 0,
  position: position,
  errorMessage: errorMessage,
  errorCode: errorCode,
);

SourceDto _source(String id, String name) => SourceDto.fromJson({
  'displayName': name,
  'homeUrl': null,
  'iconUrl': '',
  'id': id,
  'isConfigurable': false,
  'contentWarning': 'SAFE',
  'lang': 'en',
  'name': name,
  'supportsLatest': true,
  'meta': <dynamic>[],
  'extension': {
    'pkgName': 'pkg.$id',
    'repo': null,
    'isObsolete': false,
    '__typename': 'ExtensionType',
  },
  '__typename': 'SourceType',
});

void main() {
  testWidgets(
    'Server tab shows active downloads and collapses queued per source',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();

      final downloads = {
        10: _download(
          state: DownloadState.DOWNLOADING,
          chapterId: 10,
          chapterName: 'Episode 2 (ch. 2)',
          mangaId: 20,
          mangaTitle: 'Superfish',
          sourceId: 'src-a',
          progress: 0.5,
          position: 0,
        ),
        11: _download(
          state: DownloadState.QUEUED,
          chapterId: 11,
          chapterName: 'Episode 3 (ch. 3)',
          mangaId: 20,
          mangaTitle: 'Superfish',
          sourceId: 'src-a',
          position: 1,
        ),
        20: _download(
          state: DownloadState.QUEUED,
          chapterId: 20,
          chapterName: 'Chapter 66',
          mangaId: 30,
          mangaTitle: 'Star Struck',
          sourceId: 'src-b',
          position: 2,
        ),
        21: _download(
          state: DownloadState.QUEUED,
          chapterId: 21,
          chapterName: 'Chapter 67',
          mangaId: 30,
          mangaTitle: 'Star Struck',
          sourceId: 'src-b',
          position: 3,
        ),
      };
      final status = Fragment$DownloadStatusDto(
        state: DownloaderState.STARTED,
        queue: downloads.values.toList(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settledAccountAccessProvider.overrideWithValue(
              AccountAccess(capability: AccountCapability.unsupported),
            ),
            sharedPreferencesProvider.overrideWithValue(prefs),
            downloadsMapProvider.overrideWithValue(downloads),
            sourceListProvider.overrideWith(
              (ref) => Future.value([
                _source('src-a', 'Source A'),
                _source('src-b', 'Source B'),
              ]),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ServerDownloadsBody(
                downloadsChapterIds: const [10, 11, 20, 21],
                queueStatus: AsyncValue.data(status),
                toast: null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ServerDownloadsBody)),
      )!;

      // Active download is always visible.
      expect(find.text('Episode 2 (ch. 2)'), findsOneWidget);
      expect(find.textContaining('Page 10/20'), findsOneWidget);
      expect(find.textContaining('50%'), findsOneWidget);
      // Queued chapters and their source headers start collapsed.
      expect(find.text('${l10n.queued} (3)'), findsOneWidget);
      expect(find.text('Star Struck'), findsNothing);
      expect(find.text('Source A'), findsNothing);
      expect(find.text('Source B'), findsNothing);
      expect(find.text('Episode 3 (ch. 3)'), findsNothing);
      expect(find.text('Chapter 66'), findsNothing);

      await tester.tap(find.text('${l10n.queued} (3)'));
      await tester.pumpAndSettle();
      expect(find.text('Source A'), findsOneWidget);
      expect(find.text('Source B'), findsOneWidget);
      expect(find.text('Chapter 66'), findsNothing);
      expect(find.text('Episode 3 (ch. 3)'), findsNothing);

      // Expanding one source reveals only that source's chapters.
      await tester.tap(find.text('Source B'));
      await tester.pumpAndSettle();
      expect(find.text('Star Struck'), findsNWidgets(2));
      expect(find.text('Chapter 66'), findsOneWidget);
      expect(find.text('Chapter 67'), findsOneWidget);
      expect(find.text('Episode 3 (ch. 3)'), findsNothing);

      // Collapsing the queued section keeps the active download visible.
      await tester.tap(find.text('${l10n.queued} (3)'));
      await tester.pumpAndSettle();
      expect(find.text('Episode 2 (ch. 2)'), findsOneWidget);
      expect(find.text('Chapter 66'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Server tab shows paused sources with pending count and resume action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final status = Fragment$DownloadStatusDto(
      state: DownloaderState.STOPPED,
      queue: const [],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settledAccountAccessProvider.overrideWithValue(
            AccountAccess(capability: AccountCapability.unsupported),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
          downloadsMapProvider.overrideWithValue(const {}),
          sourceListProvider.overrideWith(
            (ref) => Future.value(const <SourceDto>[]),
          ),
          activeServerQueueSummaryProvider.overrideWith(
            (ref) => Stream.value(
              DownloadQueueSummaryData(
                state: DownloaderState.STOPPED,
                totalCount: 0,
                active: const [],
                pendingCount: 2,
                pausedSources: const [
                  PausedSourceSummary(
                    sourceId: 'src-a',
                    sourceName: 'Source A',
                    pausedAt: '2026-12-30T10:00:00Z',
                    pausedUntil: '2027-01-02T12:00:00Z',
                    pendingCount: 2,
                  ),
                ],
              ),
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ServerDownloadsBody(
              downloadsChapterIds: const [],
              queueStatus: AsyncValue.data(status),
              toast: null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ServerDownloadsBody)),
    )!;
    expect(find.text('${l10n.downloadsPausedSources} (1)'), findsOneWidget);
    expect(find.text('Source A'), findsOneWidget);
    expect(find.textContaining('Paused until'), findsOneWidget);
    expect(find.textContaining('2 pending'), findsOneWidget);
    expect(find.text(l10n.downloadsResumeSourceNow), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Server tab shows blocked sources with their retry message', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final status = Fragment$DownloadStatusDto(
      state: DownloaderState.STOPPED,
      queue: const [],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settledAccountAccessProvider.overrideWithValue(
            AccountAccess(capability: AccountCapability.unsupported),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
          downloadsMapProvider.overrideWithValue(const {}),
          sourceListProvider.overrideWith(
            (ref) => Future.value(const <SourceDto>[]),
          ),
          activeServerQueueSummaryProvider.overrideWith(
            (ref) => Stream.value(
              const DownloadQueueSummaryData(
                state: DownloaderState.STOPPED,
                totalCount: 0,
                active: [],
                parkedSources: [
                  ParkedSourceSummary(
                    sourceId: 'src-a',
                    sourceName: 'Source A',
                    kind: 'BLOCKED',
                    errorCode: 'CLOUDFLARE_BLOCKED',
                    message: 'Blocked by Cloudflare (IP blocked) - paused until 2026-12-31 04:15:45 UTC',
                    until: '2026-12-31T04:15:45Z',
                  ),
                ],
              ),
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ServerDownloadsBody(
              downloadsChapterIds: const [],
              queueStatus: AsyncValue.data(status),
              toast: null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ServerDownloadsBody)),
    )!;
    expect(find.text('${l10n.downloadsBlockedSources} (1)'), findsOneWidget);
    expect(find.text('Source A'), findsNothing);
    expect(
      find.textContaining('Blocked by Cloudflare (IP blocked)'),
      findsNothing,
    );
    await tester.tap(find.text('${l10n.downloadsBlockedSources} (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Source A'), findsOneWidget);
    expect(
      find.textContaining('Blocked by Cloudflare (IP blocked)'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Server tab shows failed/stuck count and invokes Retry all', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final fakeRepo = _FakeDownloadsRepo();
    final downloads = {
      11: _download(
        state: DownloadState.ERROR,
        chapterId: 11,
        chapterName: 'Chapter 1',
        mangaId: 20,
        mangaTitle: 'Superfish',
        sourceId: 'src-a',
        errorMessage: 'Chapter not found or unavailable on source',
        errorCode: 'CHAPTER_MISSING',
        position: 0,
      ),
    };
    final status = Fragment$DownloadStatusDto(
      state: DownloaderState.STARTED,
      queue: downloads.values.toList(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settledAccountAccessProvider.overrideWithValue(
            AccountAccess(capability: AccountCapability.unsupported),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
          downloadsRepositoryProvider.overrideWithValue(fakeRepo),
          downloadsMapProvider.overrideWithValue(downloads),
          sourceListProvider.overrideWith(
            (ref) => Future.value([_source('src-a', 'Source A')]),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ServerDownloadsBody(
              downloadsChapterIds: const [11],
              queueStatus: AsyncValue.data(status),
              toast: null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ServerDownloadsBody)),
    )!;
    expect(find.text(l10n.downloadsFailedOrStuck(1)), findsOneWidget);
    expect(find.text(l10n.retryAll), findsOneWidget);
    await tester.tap(find.text(l10n.retryAll));
    await tester.pumpAndSettle();
    expect(fakeRepo.retried, [11]);
    expect(tester.takeException(), isNull);
  });
}

class _FakeDownloadsRepo extends Fake implements DownloadsRepository {
  final retried = <int>[];

  @override
  Future<bool> retryDownloadChapter(int chapterId) async {
    retried.add(chapterId);
    return true;
  }
}
