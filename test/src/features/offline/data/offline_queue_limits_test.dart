import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/offline/data/offline_queue_limits.dart';

void main() {
  test('client download limits default to unlimited without server data', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(readClientDownloadLimits(prefs).isUnlimited, isTrue);
    expect(queueMaxChaptersOf(prefs), 0);
  });

  test('server-provided limits control device pull and queue defaults', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await saveClientDownloadLimits(prefs, {
      'maxActiveSeries': 4,
      'chaptersPerSeries': 2,
      'pendingPerSeries': 3,
      'queueMaxChapters': 50,
    });
    final limits = readClientDownloadLimits(prefs);
    expect(limits.effectiveMaxActiveSeries, 4);
    expect(limits.effectiveChaptersPerSeries, 2);
    expect(limits.effectiveMaxActiveChapters, 8);
    expect(limits.effectivePendingPerSeries, 3);
    expect(queueMaxChaptersOf(prefs), 50);
  });

  test('explicit local queue setting is capped by the server limit', () async {
    SharedPreferences.setMockInitialValues({
      kQueueMaxChaptersPref: 20,
      kClientDownloadLimitsKey:
          '{"maxActiveSeries":4,"chaptersPerSeries":2,"pendingPerSeries":3,"queueMaxChapters":50}',
    });
    final prefs = await SharedPreferences.getInstance();
    expect(queueMaxChaptersOf(prefs), 20);

    await prefs.setInt(kQueueMaxChaptersPref, 90);
    expect(queueMaxChaptersOf(prefs), 50);

    await prefs.setInt(kQueueMaxChaptersPref, 0);
    expect(queueMaxChaptersOf(prefs), 50);
  });
}
