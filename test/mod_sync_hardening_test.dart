// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: tests for sync hardening (Retry-After, power policy, keep-rule revisions).

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/offline/data/chapter_download_engine.dart';
import 'package:tsumiru/src/features/offline/data/keep_rule_sync.dart';
import 'package:tsumiru/src/features/offline/data/mod_download_power.dart';
import 'package:tsumiru/src/features/offline/data/offline_database.dart';
import 'package:tsumiru/src/utils/network/page_retry_after.dart';
import 'package:tsumiru/src/utils/network/retry_after.dart';

import 'helpers/fake_page_store.dart';
import 'helpers/offline_test_db.dart';

Future<SharedPreferences> _prefs([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  group('Retry-After parsing', () {
    test('parses seconds and clamps to the maximum delay', () {
      expect(parseRetryAfterDuration('7'), const Duration(seconds: 7));
      expect(parseRetryAfterDuration('0'), Duration.zero);
      expect(parseRetryAfterDuration('-5'), Duration.zero);
      expect(parseRetryAfterDuration('999999'), const Duration(hours: 1));
      expect(parseRetryAfterDuration(null), isNull);
      expect(parseRetryAfterDuration('not-a-date'), isNull);
    });

    test('parses HTTP-date values relative to now', () {
      final now = DateTime.utc(2026, 12, 29, 8);
      final header = 'Tue, 29 Dec 2026 08:00:30 GMT';
      expect(
        parseRetryAfterDuration(header, now: now),
        const Duration(seconds: 30),
      );
      expect(
        parseRetryAfterDuration('Tue, 29 Dec 2026 07:59:00 GMT', now: now),
        Duration.zero,
      );
    });

    test('page retry default is used when header is missing', () {
      final e = pageRetryAfterFromResponse(429, null);
      expect(e.statusCode, 429);
      expect(e.retryAfter, const Duration(seconds: 30));
    });
  });

  group('power / network sync policy', () {
    test('returns null when all options are off', () async {
      final prefs = await _prefs();
      expect(
        await downloadPowerRestriction(
          prefs,
          probe: () async => (charging: false, batterySaver: true),
        ),
        isNull,
      );
      expect(
        await automaticSyncRestriction(
          prefs,
          powerProbe: () async => (charging: false, batterySaver: true),
          wifiProbe: () async => false,
        ),
        isNull,
      );
    });

    test(
      'charging-only pauses until charging, battery saver pauses when on',
      () async {
        final prefs = await _prefs({kModChargingOnlyKey: true});
        expect(
          await downloadPowerRestriction(
            prefs,
            probe: () async => (charging: false, batterySaver: false),
          ),
          'charging',
        );
        expect(
          await downloadPowerRestriction(
            prefs,
            probe: () async => (charging: true, batterySaver: false),
          ),
          isNull,
        );

        await prefs.setBool(kModChargingOnlyKey, false);
        await prefs.setBool(kModBatterySaverPauseKey, true);
        expect(
          await downloadPowerRestriction(
            prefs,
            probe: () async => (charging: true, batterySaver: true),
          ),
          'battery_saver',
        );
        expect(
          await downloadPowerRestriction(
            prefs,
            probe: () async => (charging: true, batterySaver: false),
          ),
          isNull,
        );
      },
    );

    test('automatic sync respects Wi-Fi-only before power checks', () async {
      final prefs = await _prefs({kModSyncWifiOnlyKey: true});
      expect(
        await automaticSyncRestriction(
          prefs,
          powerProbe: () async => (charging: false, batterySaver: false),
          wifiProbe: () async => false,
        ),
        'wifi',
      );
      expect(
        await automaticSyncRestriction(
          prefs,
          powerProbe: () async => (charging: false, batterySaver: false),
          wifiProbe: () async => true,
        ),
        isNull,
      );
      await prefs.setBool(kModChargingOnlyKey, true);
      expect(
        await automaticSyncRestriction(
          prefs,
          powerProbe: () async => (charging: false, batterySaver: false),
          wifiProbe: () async => true,
        ),
        'charging',
      );
    });
  });

  group('keep-rule revisions', () {
    late OfflineDatabase db;

    setUp(() {
      db = testOfflineDatabase();
    });

    tearDown(() => db.close());

    test('local edits increment a persisted Lamport revision', () async {
      final prefs = await _prefs();
      await recordKeepRuleChange(prefs, 1, OfflineKeepRule.allUnread, 3);
      final first = readKeepRuleSyncState(prefs)[1]!;
      expect(first.revision, 1);

      await recordKeepRuleChange(prefs, 2, OfflineKeepRule.all, 2);
      final second = readKeepRuleSyncState(prefs)[2]!;
      expect(second.revision, 2);

      await recordKeepRuleChange(prefs, 1, OfflineKeepRule.off, 3);
      expect(readKeepRuleSyncState(prefs)[1]!.revision, 3);
      expect(readKeepRuleSyncState(prefs)[1]!.rule, OfflineKeepRule.off);
    });

    test('revision beats skewed clock timestamps for edits and tombstones', () {
      final local = KeepRuleSyncEntry(
        mangaId: 7,
        rule: OfflineKeepRule.all,
        count: 3,
        updatedAt: 9999999999999,
        revision: 1,
      );
      expect(
        isNewerServerKeepRule(
          supportsRevisions: true,
          serverRevision: 2,
          serverUpdatedAt: 1,
          serverRule: OfflineKeepRule.off,
          local: local,
        ),
        isTrue,
      );
      expect(
        isNewerServerKeepRule(
          supportsRevisions: true,
          serverRevision: 1,
          serverUpdatedAt: 1,
          serverRule: OfflineKeepRule.off,
          local: local,
        ),
        isFalse,
      );
    });

    test('legacy servers keep timestamp ordering', () {
      final local = KeepRuleSyncEntry(
        mangaId: 7,
        rule: OfflineKeepRule.all,
        count: 3,
        updatedAt: 100,
        revision: 9,
      );
      expect(
        isNewerServerKeepRule(
          supportsRevisions: false,
          serverRevision: 0,
          serverUpdatedAt: 200,
          serverRule: OfflineKeepRule.nUnread,
          local: local,
        ),
        isTrue,
      );
      expect(
        isNewerServerKeepRule(
          supportsRevisions: false,
          serverRevision: 0,
          serverUpdatedAt: 50,
          serverRule: OfflineKeepRule.nUnread,
          local: local,
        ),
        isFalse,
      );
    });
  });

  group('page download Retry-After', () {
    test('waits Retry-After and succeeds on the next attempt', () async {
      var calls = 0;
      final engine = ChapterDownloadEngine(
        fetchPage: (url) async {
          calls++;
          if (calls == 1) {
            throw const PageRetryAfterException(Duration(milliseconds: 25));
          }
          return (bytes: [1], ext: 'jpg');
        },
        writePage: FakePageStore(),
        refreshAuth: () async => true,
        maxAttempts: 2,
        backoff: (_) => Duration.zero,
      );
      final sw = Stopwatch()..start();
      final out = await engine.download(
        mangaId: 1,
        chapterId: 1,
        pages: const [(index: 0, url: '/p0')],
        isCancelled: () => false,
      );
      sw.stop();
      expect(out.succeeded, isTrue);
      expect(calls, 2);
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(15));
    });

    test('stops after maxAttempts on repeated 429 responses', () async {
      var calls = 0;
      final engine = ChapterDownloadEngine(
        fetchPage: (url) async {
          calls++;
          throw const PageRetryAfterException(Duration(milliseconds: 5));
        },
        writePage: FakePageStore(),
        refreshAuth: () async => true,
        maxAttempts: 3,
        backoff: (_) => Duration.zero,
      );
      final out = await engine.download(
        mangaId: 1,
        chapterId: 1,
        pages: const [(index: 0, url: '/p0')],
        isCancelled: () => false,
      );
      expect(out.succeeded, isFalse);
      expect(out.error, isA<PageRetryAfterException>());
      expect(calls, 3);
    });
  });
}
