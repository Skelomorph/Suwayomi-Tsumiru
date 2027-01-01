// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: tests for the Active Server and Active On Device downloads tabs.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumiru/src/features/manga_book/data/downloads/downloads_repository.dart';
import 'package:tsumiru/src/features/manga_book/domain/downloads/downloads_model.dart';
import 'package:tsumiru/src/features/manga_book/domain/downloads/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/presentation/downloads/widgets/active_downloads_body.dart';
import 'package:tsumiru/src/features/offline/data/offline_active_downloads.dart';
import 'package:tsumiru/src/features/offline/data/offline_download_progress.dart';
import 'package:tsumiru/src/features/offline/data/offline_repository.dart';
import 'package:tsumiru/src/l10n/generated/app_localizations.dart';

DownloadDto _download({
  required DownloadState state,
  required int chapterId,
  required String chapterName,
  required int mangaId,
  required String mangaTitle,
  required double progress,
  required int position,
  String? sourceName,
  int downloadCount = 0,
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
    source: sourceName == null
        ? null
        : Fragment$DownloadDto$manga$source(id: '42', name: sourceName),
    user: Fragment$DownloadDto$manga$user(
      downloadCount: downloadCount,
      inLibrary: true,
    ),
  ),
  progress: progress,
  state: state,
  tries: 0,
  position: position,
);

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

class _FakeSummaryRepo extends Fake implements DownloadsRepository {
  _FakeSummaryRepo(this.responses);
  final List<DownloadQueueSummaryData?> responses;
  int calls = 0;

  @override
  Future<DownloadQueueSummaryData?> getDownloadQueueSummary() async {
    final index = calls < responses.length ? calls : responses.length - 1;
    calls++;
    return responses[index];
  }
}

void main() {
  test(
    'active server summary retries transient failures after a first value',
    () async {
      final repo = _FakeSummaryRepo([
        const DownloadQueueSummaryData(
          state: DownloaderState.STARTED,
          totalCount: 1,
          active: [],
        ),
        null,
        const DownloadQueueSummaryData(
          state: DownloaderState.STARTED,
          totalCount: 42,
          active: [],
        ),
      ]);
      final container = ProviderContainer(
        overrides: [downloadsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final recovered = Completer<void>();
      final sub = container.listen(activeServerQueueSummaryProvider, (_, next) {
        if (next.value?.totalCount == 42 && !recovered.isCompleted) {
          recovered.complete();
        }
      });
      addTearDown(sub.close);
      final first = await container.read(
        activeServerQueueSummaryProvider.future,
      );
      expect(first.totalCount, 1);
      await recovered.future.timeout(const Duration(seconds: 6));
      expect(repo.calls, greaterThanOrEqualTo(3));
    },
  );

  test('active server downloads keep only DOWNLOADING entries in queue order', () {
    final entries = activeServerDownloads([
      _download(
        state: DownloadState.QUEUED,
        chapterId: 1,
        chapterName: 'Chapter 1',
        mangaId: 10,
        mangaTitle: 'Queued Series',
        progress: 0,
        position: 0,
      ),
      _download(
        state: DownloadState.DOWNLOADING,
        chapterId: 2,
        chapterName: 'Episode 2',
        mangaId: 20,
        mangaTitle: 'Superfish',
        progress: 0.456,
        position: 3,
      ),
      _download(
        state: DownloadState.DOWNLOADING,
        chapterId: 3,
        chapterName: 'Chapter 66',
        mangaId: 30,
        mangaTitle: 'Star Struck',
        progress: 0.004,
        position: 1,
      ),
      _download(
        state: DownloadState.ERROR,
        chapterId: 4,
        chapterName: 'Chapter 4',
        mangaId: 40,
        mangaTitle: 'Errored Series',
        progress: 0,
        position: 2,
      ),
    ]);

    expect(entries.map((e) => e.seriesTitle), ['Star Struck', 'Superfish']);
    expect(entries.map((e) => e.chapterName), ['Chapter 66', 'Episode 2']);
    expect(activeDownloadPercent(entries[0].progress), 0);
    expect(activeDownloadPercent(entries[1].progress), 46);
  });

  testWidgets('Active Server lists series, chapter and percent', (tester) async {
    final container = ProviderContainer(
      overrides: [
        activeServerQueueSummaryProvider.overrideWith(
          (ref) => Stream.value(
            DownloadQueueSummaryData(
              state: DownloaderState.STARTED,
              totalCount: 2,
              activeChapterTotals: const {20: 113},
              active: [
                _download(
                  state: DownloadState.DOWNLOADING,
                  chapterId: 2,
                  chapterName: 'Episode 2 (ch. 2)',
                  mangaId: 20,
                  mangaTitle: 'Superfish',
                  sourceName: 'MangaFire',
                  downloadCount: 12,
                  progress: 0.5,
                  position: 1,
                ),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _app(const ActiveServerDownloadsBody()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Superfish'), findsOneWidget);
    expect(find.text('Episode 2 (ch. 2)'), findsOneWidget);
    expect(find.text('Source: MangaFire'), findsOneWidget);
    expect(find.text('Downloaded: 12/113 (11%)'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('Episode 1 (ch. 1)'), findsNothing);
  });

  testWidgets('Active On Device lists only downloading chapters with live percent', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        offlineEnabledProvider.overrideWithValue(true),
        offlineActiveDownloadsProvider.overrideWith(
          (ref) => Stream.value(const [
            OfflineActiveDownload(
              mangaId: 20,
              chapterId: 12,
              seriesTitle: 'Superfish',
              chapterName: 'Episode 2 (ch. 2)',
            ),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(offlineDownloadProgressProvider.notifier)
        .start(12, total: 8, done: 3);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _app(const ActiveDeviceDownloadsBody()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Superfish'), findsOneWidget);
    expect(find.text('Episode 2 (ch. 2)'), findsOneWidget);
    expect(find.text('38%'), findsOneWidget);
  });

  testWidgets(
    'Active On Device hides stale rows that have no live progress',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          offlineEnabledProvider.overrideWithValue(true),
          offlineActiveDownloadsProvider.overrideWith(
            (ref) => Stream.value(const [
              OfflineActiveDownload(
                mangaId: 20,
                chapterId: 11,
                seriesTitle: 'Stale Series',
                chapterName: 'Pending Chapter',
              ),
              OfflineActiveDownload(
                mangaId: 20,
                chapterId: 12,
                seriesTitle: 'Superfish',
                chapterName: 'Episode 2 (ch. 2)',
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(offlineDownloadProgressProvider.notifier)
          .start(12, total: 8, done: 4);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _app(const ActiveDeviceDownloadsBody()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Stale Series'), findsNothing);
      expect(find.text('Pending Chapter'), findsNothing);
      expect(find.text('Superfish'), findsOneWidget);
      expect(find.text('Episode 2 (ch. 2)'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
    },
  );

  testWidgets('Active On Device shows empty state when idle', (tester) async {
    final container = ProviderContainer(
      overrides: [
        offlineActiveDownloadsProvider.overrideWith(
          (ref) => Stream.value(const <OfflineActiveDownload>[]),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _app(const ActiveDeviceDownloadsBody()),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(ActiveDeviceDownloadsBody)),
    )!;
    expect(find.text(l10n.downloadsActiveOnDeviceEmpty), findsOneWidget);
  });
}
