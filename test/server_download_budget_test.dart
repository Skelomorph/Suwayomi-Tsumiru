// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: tests for uncapped client -> server download requests.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/offline/data/server_download_budget.dart';

void main() {
  test('orders all candidates by chapter index with no budget cap', () {
    final ids = chooseServerDownloadIds(
      candidates: [9, 3, 7, 1, 5],
      chapterIndex: {9: 9, 3: 3, 7: 7, 1: 1, 5: 5},
      pendingCount: 9,
      budget: 12,
      perManga: 3,
    );
    expect(ids, [1, 3, 5, 7, 9]);
  });

  test('sends all candidates even when pending count is above old budget', () {
    expect(
      chooseServerDownloadIds(
        candidates: [10, 11, 12, 13],
        chapterIndex: {10: 1, 11: 2, 12: 3, 13: 4},
        pendingCount: 10,
        budget: 12,
        perManga: 3,
      ),
      [10, 11, 12, 13],
    );
    expect(
      chooseServerDownloadIds(
        candidates: [10, 11],
        chapterIndex: {10: 1, 11: 2},
        pendingCount: 12,
        budget: 12,
        perManga: 3,
      ),
      [10, 11],
    );
  });

  test('explicit user action also sends all candidates', () {
    expect(
      chooseServerDownloadIds(
        candidates: [10, 12, 11],
        chapterIndex: {10: 1, 11: 2, 12: 3},
        pendingCount: 12,
        budget: 12,
        perManga: 1,
        userInitiated: true,
      ),
      [10, 11, 12],
    );
  });

  test('keep-rule batch sends every candidate, not one capped batch', () {
    expect(
      chooseServerDownloadIds(
        candidates: [10, 11, 12, 13, 14],
        chapterIndex: {10: 5, 11: 4, 12: 3, 13: 2, 14: 1},
        pendingCount: 13,
        budget: 12,
        perManga: 3,
        allowOverBudget: true,
      ),
      [14, 13, 12, 11, 10],
    );
  });

  test('stale, errored, expired, and parked/throttled pending entries stop blocking dedupe', () {
    final now = 10 * 60 * 1000;
    final pending = {
      1: now - 1000, // fresh, not queued yet
      2: now - 100000, // aged, absent from server queue
      3: now - 1000, // errored on server
      4: now - 1000, // still queued
      5: now - 1000, // settled
      6: now - 3 * 60 * 60 * 1000, // TTL expired
      7: now - 1000, // queued but source parked/throttled
    };
    final pruned = pruneServerEnqueuePending(
      pending: pending,
      nowMs: now,
      settledIds: {5},
      queuedChapterIds: {4, 7},
      erroredChapterIds: {3},
      blockedChapterIds: {7},
    );
    expect(pruned.keys.toSet(), {1, 4});
  });

  test('dedupe skips chapters already in the server queue', () {
    final remaining = excludeQueuedServerDownloadCandidates(
      candidates: {1, 2, 3, 4},
      queuedChapterIds: const [2, 4, 99],
    );
    expect(remaining, {1, 3});
  });

  test('parked sources are not filtered by the client', () {
    expect(
      chooseServerDownloadIds(
        candidates: {10, 11, 12, 13},
        chapterIndex: {10: 1, 11: 2, 12: 3, 13: 4},
      ),
      [10, 11, 12, 13],
    );
  });
}
