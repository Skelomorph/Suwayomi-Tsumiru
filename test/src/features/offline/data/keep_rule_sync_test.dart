import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/offline/data/keep_rule_sync.dart';
import 'package:tsumiru/src/features/offline/data/offline_database.dart';

import '../../../../helpers/offline_test_db.dart';

void main() {
  late OfflineDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    db = testOfflineDatabase();
    await db.upsertMangaMetadata(
      id: 1,
      title: 'Manga',
      updatedAt: DateTime(2026),
    );
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() => db.close());

  test('existing local keep rules seed the sync payload once', () async {
    await db.setKeepRule(1, OfflineKeepRule.nUnread, 5);

    final first = await collectLocalKeepRulesForSync(prefs, db);
    expect(first, hasLength(1));
    expect(first.single['mangaId'], 1);
    expect(first.single['rule'], 'nUnread');
    expect(first.single['keepUnreadCount'], 5);
    final seededAt = first.single['updatedAt'] as int;
    expect(seededAt, greaterThan(0));

    final second = await collectLocalKeepRulesForSync(prefs, db);
    expect(second.single['updatedAt'], seededAt);
  });

  test(
    'recorded edits advance timestamps and publish off tombstones',
    () async {
      await db.setKeepRule(1, OfflineKeepRule.allUnread, 3);
      await recordKeepRuleChange(prefs, 1, OfflineKeepRule.allUnread, 3);
      final first = await collectLocalKeepRulesForSync(prefs, db);
      final firstAt = first.single['updatedAt'] as int;

      await db.setKeepRule(1, OfflineKeepRule.off, 3);
      await recordKeepRuleChange(prefs, 1, OfflineKeepRule.off, 3);
      final second = await collectLocalKeepRulesForSync(prefs, db);
      expect(second.single['rule'], 'off');
      expect(second.single['updatedAt'] as int, greaterThan(firstAt));
    },
  );

  test('a legacy DB edit is detected and published on the next sync', () async {
    await db.setKeepRule(1, OfflineKeepRule.all, 3);
    final first = await collectLocalKeepRulesForSync(prefs, db);
    final firstAt = first.single['updatedAt'] as int;

    // Simulate a rule change path that did not call recordKeepRuleChange.
    await db.setKeepRule(1, OfflineKeepRule.nUnread, 10);
    final second = await collectLocalKeepRulesForSync(prefs, db);
    expect(second.single['rule'], 'nUnread');
    expect(second.single['keepUnreadCount'], 10);
    expect(second.single['updatedAt'] as int, greaterThan(firstAt));
  });

  test('malformed sync state is ignored safely', () async {
    await prefs.setString(kKeepRuleSyncStateKey, '{not json');
    expect(readKeepRuleSyncState(prefs), isEmpty);
    final payload = await collectLocalKeepRulesForSync(prefs, db);
    expect(payload, isEmpty);
  });
}
