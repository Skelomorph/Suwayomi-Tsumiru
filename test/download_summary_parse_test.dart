// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: tests for parsing the queue summary including parked/blocked sources.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/manga_book/data/downloads/downloads_repository.dart';

void main() {
  test('parses paused and parked sources from queue summary', () {
    final summary = parseDownloadQueueSummary({
      'state': 'STARTED',
      'totalCount': 297,
      'pendingCount': 189,
      'pausedSources': [
        {
          'sourceId': '6084907896154116083',
          'sourceName': 'MangaFire',
          'pausedAt': '2026-12-30T16:15:00Z',
          'pausedUntil': '2026-12-31T16:15:00Z',
          'pendingCount': 189,
          'setBy': 'user:1',
          'reason': 'admin pause',
        },
      ],
      'parkedSources': [
        {
          'sourceId': '6084907896154116083',
          'sourceName': 'MangaFire',
          'status': 403,
          'kind': 'BLOCKED',
          'errorCode': 'CLOUDFLARE_BLOCKED',
          'message': 'Blocked by Cloudflare (IP blocked) - paused until 2026-12-31 04:15:45 UTC',
          'until': '2026-12-31T04:15:45Z',
          // GraphQL Long scalar serializes as a string on the wire.
          'untilMs': '1798690545000',
        },
      ],
      'active': [
        {
          'chapter': {
            'id': 5,
            'name': 'Chapter 5',
            'sourceOrder': 1,
            'pageCount': 20,
            'user': {'isDownloaded': false, '__typename': 'ChapterUserType'},
            '__typename': 'ChapterType',
          },
          'manga': {
            'id': 7,
            'title': 'Superfish',
            'thumbnailUrl': null,
            'user': {
              'downloadCount': 12,
              'inLibrary': true,
              '__typename': 'MangaUserType',
            },
            'chapters': {'totalCount': 113, '__typename': 'ChapterNodeList'},
            'source': {
              'id': '6084907896154116083',
              'name': 'MangaFire',
              '__typename': 'SourceType',
            },
            '__typename': 'MangaType',
          },
          'progress': 0.4,
          'state': 'DOWNLOADING',
          'tries': 0,
          'position': 0,
          '__typename': 'DownloadType',
        },
      ],
    });
    expect(summary.active.single.manga.source?.name, 'MangaFire');
    expect(summary.activeChapterTotals[7], 113);
    expect(summary.active.single.manga.user.downloadCount, 12);
    expect(summary.totalCount, 297);
    expect(summary.pendingCount, 189);
    expect(summary.pausedSources.single.displayName, 'MangaFire');
    expect(summary.pausedSources.single.pendingCount, 189);
    expect(summary.parkedSources.single.displayName, 'MangaFire');
    expect(summary.parkedSources.single.kind, 'BLOCKED');
    expect(summary.parkedSources.single.errorCode, 'CLOUDFLARE_BLOCKED');
    expect(summary.parkedSources.single.status, 403);
    expect(summary.parkedSources.single.untilMs, 1798690545000);
    expect(
      summary.parkedSources.single.message,
      contains('Blocked by Cloudflare'),
    );
  });

  test('older summary without parkedSources parses with an empty list', () {
    final summary = parseDownloadQueueSummary({
      'state': 'STOPPED',
      'totalCount': 0,
      'pendingCount': 0,
      'pausedSources': <dynamic>[],
      'active': <dynamic>[],
    });
    expect(summary.parkedSources, isEmpty);
    expect(summary.pausedSources, isEmpty);
  });
}
