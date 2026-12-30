// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: tests for trimming excess queued chapters without deleting files.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/offline/data/offline_database.dart';

import '../../../../helpers/offline_test_db.dart';

void main() {
  late OfflineDatabase db;
  setUp(() => db = testOfflineDatabase());
  tearDown(() => db.close());

  Future<void> seed(int id, {required int updatedMinute}) =>
      db.upsertChapterMetadata(
        id: id,
        mangaId: 1,
        name: 'Ch $id',
        chapterIndex: id,
        isRead: false,
        lastPageRead: 0,
        isBookmarked: false,
        serverIsDownloaded: false,
        pageCount: 10,
        updatedAt: DateTime.utc(2026, 1, 1, 0, updatedMinute),
      );

  test('trim keeps downloading, pinned, and newest queued chapters', () async {
    for (var id = 1; id <= 6; id++) {
      await seed(id, updatedMinute: id);
    }
    await db.setChapterDeviceState(1, OfflineDeviceState.downloading);
    await db.setChapterPinned(2, true);
    for (final id in [2, 3, 4, 5, 6]) {
      await db.setChapterDeviceState(id, OfflineDeviceState.queued);
    }

    expect(await db.watchPendingCount().first, 6);
    final removed = await db.trimQueuedToLimit(3);

    expect(removed.toSet(), {3, 4, 5});
    expect(await db.watchPendingCount().first, 3);
    expect((await db.chapterById(1))!.deviceState, OfflineDeviceState.downloading);
    expect((await db.chapterById(2))!.deviceState, OfflineDeviceState.queued);
    expect((await db.chapterById(6))!.deviceState, OfflineDeviceState.queued);
    expect((await db.chapterById(3))!.deviceState, OfflineDeviceState.none);
    expect((await db.chapterById(4))!.deviceState, OfflineDeviceState.none);
    expect((await db.chapterById(5))!.deviceState, OfflineDeviceState.none);
  });
}
