// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: tests for the 6-hour Failed on-device chapter auto-retry.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/offline/data/offline_database.dart';

import '../../../../helpers/offline_test_db.dart';

void main() {
  late OfflineDatabase db;
  setUp(() => db = testOfflineDatabase());
  tearDown(() => db.close());

  Future<void> seed(int id) => db.upsertChapterMetadata(
    id: id,
    mangaId: 1,
    name: 'c$id',
    chapterIndex: id,
    isRead: false,
    lastPageRead: 0,
    isBookmarked: false,
    serverIsDownloaded: true,
    pageCount: 1,
    updatedAt: DateTime(2026),
  );

  test('failed chapters record failedAt and are due once the cutoff passes', () async {
    await seed(1);
    await db.setChapterDeviceState(
      1,
      OfflineDeviceState.error,
      failureReason: 'boom',
      failedAt: DateTime(2026, 1, 1, 0),
    );
    final failed = (await db.chapterById(1))!;
    expect(failed.failedAt, DateTime(2026, 1, 1, 0));
    expect(failed.failureReason, 'boom');

    expect(await db.failedChaptersDue(DateTime(2025, 12, 31, 23, 59)), isEmpty);
    expect(
      (await db.failedChaptersDue(DateTime(2026, 1, 1, 6))).map((c) => c.id),
      [1],
    );

    await db.setChapterDeviceState(1, OfflineDeviceState.queued);
    final queued = (await db.chapterById(1))!;
    expect(queued.failedAt, isNull);
    expect(queued.failureReason, isNull);
    expect(await db.failedChaptersDue(DateTime(2027)), isEmpty);
  });

  test('failedAt defaults to now and non-error chapters are never due', () async {
    await seed(2);
    final before = DateTime.now().subtract(const Duration(seconds: 2));
    await db.setChapterDeviceState(
      2,
      OfflineDeviceState.error,
      failureReason: 'late failure',
    );
    final failed = (await db.chapterById(2))!;
    expect(failed.failedAt, isNotNull);
    expect(failed.failedAt!.isAfter(before), isTrue);
    expect(
      await db.failedChaptersDue(DateTime.now().subtract(const Duration(hours: 6))),
      isEmpty,
    );
    await seed(3);
    await db.setChapterDeviceState(3, OfflineDeviceState.downloaded);
    // Only the failed chapter is due; a downloaded chapter is never returned.
    expect(
      (await db.failedChaptersDue(DateTime(2030))).map((c) => c.id),
      [2],
    );
  });
}
