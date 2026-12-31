// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/account/data/account_permission.dart';
import 'package:tsumiru/src/features/offline/data/chapter_commit.dart';
import 'package:tsumiru/src/features/offline/data/chapter_download_engine.dart';
import 'package:tsumiru/src/features/offline/data/offline_database.dart';
import 'package:tsumiru/src/features/offline/data/offline_download_coordinator.dart';
import 'package:tsumiru/src/features/offline/data/offline_download_manager.dart';
import 'package:tsumiru/src/graphql/__generated__/schema.graphql.dart';

import '../../../../helpers/fake_page_store.dart';
import '../../../../helpers/offline_test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late OfflineDatabase db;
  late FakePageStore store;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ChapterFileLock.resetForTest();
    OfflineDownloadCoordinator.resetSharedStateForTest();
    db = testOfflineDatabase();
    store = FakePageStore();
  });
  tearDown(() => db.close());

  Future<void> seedChapter(int id, int mangaId, int pageCount) =>
      db.upsertChapterMetadata(
        id: id,
        mangaId: mangaId,
        name: 'c$id',
        chapterIndex: 1,
        isRead: false,
        lastPageRead: 0,
        isBookmarked: false,
        serverIsDownloaded: true,
        pageCount: pageCount,
        updatedAt: DateTime(2026),
      );

  /// Build a coordinator whose engine fetches with the given behaviour.
  OfflineDownloadCoordinator coord({
    List<String> pages = const ['/p/0', '/p/1', '/p/2'],
    bool fail = false,
    bool auth401 = false,
    bool refreshOk = false,
    bool Function()? persistedPaused,
    Future<void> Function()? onFetch,
    Future<int> Function(int, int)? measureOverride,
    bool pageOffline = false,
    Object? resolveThrows,
    void Function()? onServerUnreachable,
    Future<void> Function()? onPermissionDenied,
    Future<void> Function()? onResolve,
    bool Function()? isCurrentSession,
    bool Function()? requiresAuth,
    int parallelPageLimit = 5,
  }) {
    final engine = ChapterDownloadEngine(
      writePage: store,
      parallelPageLimit: parallelPageLimit,
      maxAttempts: 2,
      backoff: (_) => Duration.zero,
      refreshAuth: () async => refreshOk,
      fetchPage: (url) async {
        if (onFetch != null) await onFetch();
        if (pageOffline) throw const PageOfflineException('test-offline');
        if (auth401 || (requiresAuth?.call() ?? false)) {
          throw const PageAuthException();
        }
        if (fail) throw Exception('boom');
        return (bytes: [1, 2, 3], ext: 'jpg');
      },
    );
    return OfflineDownloadCoordinator(
      db: db,
      engine: engine,
      store: store,
      resolvePages: (_) async {
        await onResolve?.call();
        if (resolveThrows != null) throw resolveThrows;
        return pages;
      },
      persistedPaused: persistedPaused,
      onServerUnreachable: onServerUnreachable,
      onPermissionDenied: onPermissionDenied,
      isCurrentSession: isCurrentSession,
    );
  }

  test(
    'permission denial pauses the queue and keeps completed chapters',
    () async {
      await seedChapter(1, 7, 3);
      await seedChapter(2, 7, 3);
      await seedChapter(3, 7, 3);
      await db.setChapterDeviceState(
        3,
        OfflineDeviceState.downloaded,
        bytes: 99,
      );
      var denied = 0;
      final coordinator = coord(
        resolveThrows: const AccountPermissionDenied(
          Enum$UserPermission.DOWNLOAD_CHAPTERS,
        ),
        onPermissionDenied: () async {
          denied++;
        },
      );
      await coordinator.queueChapter(1);
      await coordinator.queueChapter(2);
      await coordinator.pumpDownloads();
      expect(denied, 1);
      final states = [
        (await db.chapterById(1))!.deviceState,
        (await db.chapterById(2))!.deviceState,
      ];
      expect(states.where((s) => s == OfflineDeviceState.error).length, 1);
      expect(states.where((s) => s == OfflineDeviceState.queued).length, 1);
      expect(
        (await db.chapterById(3))!.deviceState,
        OfflineDeviceState.downloaded,
      );
      expect((await db.chapterById(3))!.bytes, 99);
    },
  );

  test('resume fetches only missing pages, and an incomplete chapter '
      'publishes nothing', () async {
    await seedChapter(1, 7, 3);
    // A previous run got page 0 down before it was killed.
    store.seedStaged(1, {0: 3}, indices: [0, 1, 2]);
    await coord().enqueueChapter((await db.chapterById(1))!);
    expect(
      (await db.chapterById(1))!.deviceState,
      OfflineDeviceState.downloaded,
    );
    expect(store.pages.keys.toSet(), {'1/1', '1/2'}); // only the 2 missing

    await seedChapter(2, 7, 3);
    // Cancelled once the download is under way, so pages are missing when
    // the engine unwinds. The chapter must be absent, not a short one.
    late OfflineDownloadCoordinator c;
    c = coord(onFetch: () async => c.cancel(2));
    await c.enqueueChapter((await db.chapterById(2))!);

    expect(
      (await db.chapterById(2))!.deviceState,
      isNot(OfflineDeviceState.downloaded),
    );
    expect(await db.downloadedPageCount(2), 0);
    expect(
      store.committed,
      isNot(contains(2)),
      reason: 'nothing was published',
    );
    expect(
      store.manifests.containsKey(2),
      isTrue,
      reason: 'staging survives for the resume',
    );
  });

  test('a chapter deleted mid-download is not saved', () async {
    await seedChapter(1, 7, 2);
    // A delete-then-requeue while the download ran: the pages in staging belong
    // to a generation nobody is waiting for.
    final c = coord(
      pages: const ['/p/0', '/p/1'],
      onFetch: () async => db.bumpChapterGeneration(1),
    );
    await c.enqueueChapter((await db.chapterById(1))!);

    expect(
      (await db.chapterById(1))!.deviceState,
      isNot(OfflineDeviceState.downloaded),
    );
    expect(store.committed, isEmpty);
    expect(
      store.manifests.containsKey(1),
      isFalse,
      reason: 'refused staging is dropped, not left to accumulate',
    );
  });

  group('parking on a dead network reports it', () {
    // Parking the pump is only half a plan: the reconnect that restarts it is
    // driven by the server-unreachable flag going up and back down. A park that
    // stays quiet strands the whole queue until the app restarts, with nothing
    // on screen saying why. Both park paths must raise it.

    test(
      'a page fetch that goes offline reports the server unreachable',
      () async {
        await seedChapter(1, 7, 3);
        var reported = false;
        await coord(
          pageOffline: true,
          onServerUnreachable: () => reported = true,
        ).enqueueChapter((await db.chapterById(1))!);

        expect(
          reported,
          isTrue,
          reason: 'without this the reconnect listener never fires',
        );
        expect(
          (await db.chapterById(1))!.deviceState,
          OfflineDeviceState.downloading,
          reason: 'left resumable, not errored',
        );
      },
    );
  });

  test(
    'a failed re-download preserves the chapter already on device',
    () async {
      await seedChapter(1, 7, 3);
      store.seedCommitted(1, {0: 10, 1: 10, 2: 10});
      await db.setChapterDeviceState(1, OfflineDeviceState.downloaded);
      final manager = OfflineDownloadManager(
        db: db,
        store: store,
        fetchPageUrls: (_) async => ['/a', '/b', '/c'],
        fetchBytes: (_) async => throw Exception('network died'),
      );

      await expectLater(
        manager.downloadChapter((await db.chapterById(1))!),
        throwsException,
      );

      expect(
        store.committed.containsKey(1),
        isTrue,
        reason: 'the previous copy survives a failed attempt',
      );
      expect(store.deletedChapters, isNot(contains(1)));
    },
  );

  test('next queued chapter uses 4 series with up to 2 chapters each', () {
    final mangaOf = {
      10: 1, 11: 1, 12: 1, 13: 1,
      20: 2, 21: 2, 22: 2, 23: 2,
      30: 3, 31: 3, 32: 3, 33: 3,
      40: 4, 41: 4, 42: 4,
      50: 5,
    };
    final queued = [
      10, 11, 12, 13, 20, 21, 22, 23, 30, 31, 32, 33, 40, 41, 42, 50,
    ];
    int? pick(Map<int, int> activeManga) => chooseNextQueuedChapter(
      queuedIds: queued.where((id) => !activeManga.containsKey(id)),
      mangaOf: mangaOf,
      activeIds: activeManga.keys.toSet(),
      deletingIds: const {},
      activeMangaOf: activeManga,
    );
    // Starts series 2, 3 and 4 before filling series 1's second slot.
    expect(pick({10: 1}), 20);
    expect(pick({10: 1, 20: 2}), 30);
    expect(pick({10: 1, 20: 2, 30: 3}), 40);
    // With 4 series active, a 5th series is not started; active series fill to 2.
    expect(pick({10: 1, 20: 2, 30: 3, 40: 4}), 11);
    // A series at 2 active chapters is skipped; the next active series fills.
    expect(pick({10: 1, 11: 1, 20: 2, 30: 3, 40: 4}), 21);
    // Once only 3 series remain active, a new series may start.
    expect(pick({10: 1, 11: 1, 20: 2, 30: 3}), 40);
  });
}
