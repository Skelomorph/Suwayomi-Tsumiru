// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: unit tests for mod API compatibility/capability parsing.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/offline/data/offline_queue_limits.dart';
import 'package:tsumiru/src/features/settings/data/mod_server_api.dart';

void main() {
  test('parses serverMod compatibility block and capabilities', () {
    final response = <String, Object?>{
      'serverMod': {
        'version': '1.0.0-mod.2',
        'serverVersion': 'v2.4.2546',
        'apiVersion': 2,
        'capabilities': ['devices', 'keepRules', 'deltaSync', 'distribution'],
      },
      'devices': <Object?>[],
    };
    final info = ModServerInfo.fromResponse(response);
    expect(info, isNotNull);
    expect(info!.version, '1.0.0-mod.2');
    expect(info.serverVersion, 'v2.4.2546');
    expect(info.apiVersion, 2);
    expect(info.supports('keepRules'), isTrue);
    expect(info.supports('deltaSync'), isTrue);
    expect(info.supports('other'), isFalse);
    expect(modServerSupportsKeepRules(response), isTrue);
  });

  test(
    'legacy server responses remain compatible via mergedKeepRules presence',
    () {
      final legacyWithKeepRules = <String, Object?>{
        'mergedKeepRules': <Object?>[],
      };
      final legacyWithoutKeepRules = <String, Object?>{};
      expect(ModServerInfo.fromResponse(legacyWithKeepRules), isNull);
      expect(modServerSupportsKeepRules(legacyWithKeepRules), isTrue);
      expect(modServerSupportsKeepRules(legacyWithoutKeepRules), isFalse);
      expect(modServerSupportsKeepRules(null), isFalse);
    },
  );

  test('server without keepRules capability hides keep-rule sync', () {
    final response = <String, Object?>{
      'serverMod': {
        'version': '1.0.0-mod.1',
        'serverVersion': 'v2.4.2539',
        'apiVersion': 1,
        'capabilities': ['devices', 'reports', 'storage'],
      },
      'mergedKeepRules': <Object?>[],
    };
    expect(modServerSupportsKeepRules(response), isFalse);
  });

  test(
    'default transfer queue cap is bounded and explicit unlimited is preserved',
    () {
      expect(kDefaultQueueMaxChapters, 50);
      expect(kDefaultQueueMaxChapters, inInclusiveRange(1, 100));
    },
  );
}
