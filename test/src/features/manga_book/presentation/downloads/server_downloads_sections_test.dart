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
import 'package:tsumiru/src/features/manga_book/domain/downloads/downloads_model.dart';
import 'package:tsumiru/src/features/manga_book/domain/downloads/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/domain/downloads_queue/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/presentation/downloads/controller/downloads_controller.dart';
import 'package:tsumiru/src/features/manga_book/presentation/downloads/widgets/server_downloads_body.dart';
import 'package:tsumiru/src/global_providers/global_providers.dart';
import 'package:tsumiru/src/l10n/generated/app_localizations.dart';

DownloadDto _download({
  required DownloadState state,
  required int chapterId,
  required String chapterName,
  required int mangaId,
  required String mangaTitle,
  double progress = 0,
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
  ),
  progress: progress,
  state: state,
  tries: 0,
  position: position,
);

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
          progress: 0.5,
          position: 0,
        ),
        11: _download(
          state: DownloadState.QUEUED,
          chapterId: 11,
          chapterName: 'Episode 3 (ch. 3)',
          mangaId: 20,
          mangaTitle: 'Superfish',
          position: 1,
        ),
        20: _download(
          state: DownloadState.QUEUED,
          chapterId: 20,
          chapterName: 'Chapter 66',
          mangaId: 30,
          mangaTitle: 'Star Struck',
          position: 2,
        ),
        21: _download(
          state: DownloadState.QUEUED,
          chapterId: 21,
          chapterName: 'Chapter 67',
          mangaId: 30,
          mangaTitle: 'Star Struck',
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
              (ref) => Future.value(const <SourceDto>[]),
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
      expect(find.textContaining('10/20 pages'), findsOneWidget);
      // Queued chapters and their source headers start collapsed.
      expect(find.text('${l10n.queued} (3)'), findsOneWidget);
      expect(find.text('Star Struck'), findsNothing);
      expect(find.text('Episode 3 (ch. 3)'), findsNothing);
      expect(find.text('Chapter 66'), findsNothing);

      await tester.tap(find.text('${l10n.queued} (3)'));
      await tester.pumpAndSettle();
      expect(find.text('Star Struck'), findsOneWidget);
      expect(find.text('Chapter 66'), findsNothing);
      expect(find.text('Episode 3 (ch. 3)'), findsNothing);

      // Expanding one source reveals only that source's chapters.
      await tester.tap(find.text('Star Struck'));
      await tester.pumpAndSettle();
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
}
