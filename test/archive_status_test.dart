// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: tests for archive status parsing/display rules.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/settings/data/mod_server_api.dart';

void main() {
  group('ModArchiveStatus', () {
    test('unavailable archive blocks fallback and shows warning', () {
      final status = ModArchiveStatus.fromResponse({
        'enabled': true,
        'available': false,
        'reason': 'Archive mount unavailable',
        'checkedAt': 1798665000,
        'stale': false,
        'indexAvailable': true,
        'indexedChapters': 120,
        'fallbackBlocked': true,
      });
      expect(status, isNotNull);
      expect(status!.enabled, isTrue);
      expect(status.available, isFalse);
      expect(status.fallbackBlocked, isTrue);
      expect(status.showWarning, isTrue);
      expect(status.reason, 'Archive mount unavailable');
      expect(status.indexedChapters, 120);
    });

    test('available or disabled archive hides warning', () {
      final available = ModArchiveStatus.fromResponse({
        'enabled': true,
        'available': true,
        'indexAvailable': true,
        'indexedChapters': 5,
        'fallbackBlocked': false,
      });
      expect(available!.showWarning, isFalse);

      final disabled = ModArchiveStatus.fromResponse({
        'enabled': false,
        'available': true,
        'fallbackBlocked': false,
      });
      expect(disabled!.showWarning, isFalse);

      final disabledUnavailable = ModArchiveStatus.fromResponse({
        'enabled': false,
        'available': false,
        'fallbackBlocked': true,
      });
      expect(disabledUnavailable!.showWarning, isFalse);
    });

    test('missing or invalid payload returns null', () {
      expect(ModArchiveStatus.fromResponse(null), isNull);
      expect(ModArchiveStatus.fromResponse({}), isNull);
      expect(ModArchiveStatus.fromResponse({'available': 'yes'}), isNull);
    });
  });
}
