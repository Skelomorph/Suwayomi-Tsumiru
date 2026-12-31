// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/offline/data/offline_chapter_catchup.dart';

typedef _Node = ({int mangaId, int fetchedAt});

void main() {
  test(
    'auto-download checks only series with new chapters since the last check',
    () async {
      final calls = <int>[];
      Future<List<_Node>?> fetch(int page) async {
        calls.add(page);
        return [
          (mangaId: 1, fetchedAt: 300),
          (mangaId: 2, fetchedAt: 250),
          (mangaId: 3, fetchedAt: 200),
          (mangaId: 1, fetchedAt: 100), // at the watermark — scan ends here
          (mangaId: 4, fetchedAt: 50),
        ];
      }

      final scan = await touchedSinceWatermark(
        fetchPage: fetch,
        keepRuleManga: {1, 3, 4},
        watermark: 100,
      );
      expect(
        scan.touched,
        {1, 3},
        reason:
            'manga 2 has no keep rule, manga 4 is behind the watermark; '
            'manga 1 at the boundary second is re-included',
      );
      expect(scan.newestFetchedAt, 300);
      expect(scan.sawWatermark, isTrue);
      expect(calls, [0], reason: 'the sub-watermark entry ends the scan');
    },
  );

  test(
    'backfill rotates stale keep-rule series when more stale series than batch size',
    () {
      final keepRule = [for (var i = 1; i <= 30; i++) i];
      final stale = {for (var i = 1; i <= 30; i++) i};
      var cursor = 0;
      final seen = <int>{};
      for (var pass = 0; pass < 3; pass++) {
        final batch = selectKeepRuleBackfill(
          keepRuleManga: keepRule,
          alreadyTouched: const {},
          staleManga: stale,
          cursor: cursor,
          batchSize: 10,
        );
        expect(batch.ids, hasLength(10));
        seen.addAll(batch.ids);
        cursor = batch.nextCursor;
      }
      expect(seen, hasLength(30), reason: 'every stale series must be reached');
    },
  );

  test(
    'backfill prioritizes stale keep-rule series then rotates through untouched series',
    () {
      final first = selectKeepRuleBackfill(
        keepRuleManga: [1, 2, 3, 4, 5, 6],
        alreadyTouched: {2},
        staleManga: {5},
        cursor: 0,
        batchSize: 3,
      );
      expect(first.ids, {5, 1, 3});
      expect(first.nextCursor, 3);

      final second = selectKeepRuleBackfill(
        keepRuleManga: [1, 2, 3, 4, 5, 6],
        alreadyTouched: {2},
        staleManga: const {},
        cursor: first.nextCursor,
        batchSize: 3,
      );
      expect(second.ids, {4, 5, 6});
      expect(second.nextCursor, 0);

      final allTouched = selectKeepRuleBackfill(
        keepRuleManga: [1, 2],
        alreadyTouched: {1, 2},
        staleManga: const {},
        cursor: 1,
        batchSize: 10,
      );
      expect(allTouched.ids, isEmpty);
    },
  );
}
