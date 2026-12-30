// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: tests for bounded server-download enqueue batches.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/offline/data/server_download_budget.dart';

void main() {
  test('orders next-up chapters by index and caps per series and budget', () {
    final ids = chooseServerDownloadIds(
      candidates: [9, 3, 7, 1, 5],
      chapterIndex: {9: 9, 3: 3, 7: 7, 1: 1, 5: 5},
      pendingCount: 9,
      budget: 12,
      perManga: 3,
    );
    expect(ids, [1, 3, 5]);
  });

  test('uses remaining device budget and pauses when full', () {
    expect(
      chooseServerDownloadIds(
        candidates: [10, 11, 12, 13],
        chapterIndex: {10: 1, 11: 2, 12: 3, 13: 4},
        pendingCount: 10,
        budget: 12,
        perManga: 3,
      ),
      [10, 11],
    );
    expect(
      chooseServerDownloadIds(
        candidates: [10, 11],
        chapterIndex: {10: 1, 11: 2},
        pendingCount: 12,
        budget: 12,
        perManga: 3,
      ),
      isEmpty,
    );
  });

  test('explicit user action bypasses batch caps', () {
    expect(
      chooseServerDownloadIds(
        candidates: [10, 11, 12],
        chapterIndex: {10: 1, 11: 2, 12: 3},
        pendingCount: 12,
        budget: 12,
        perManga: 1,
        userInitiated: true,
      ),
      [10, 11, 12],
    );
  });
}
