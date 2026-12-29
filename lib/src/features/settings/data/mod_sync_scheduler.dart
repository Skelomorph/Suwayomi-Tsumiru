// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: periodic device sync scheduler with configurable cadence.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../global_providers/global_providers.dart';
import '../../offline/data/mod_download_power.dart';
import 'cross_device_downloads.dart';
import 'mod_server_api.dart';

ModSyncScheduler? activeModSyncScheduler;

void startModSyncScheduler(ProviderContainer container) {
  activeModSyncScheduler?.dispose();
  activeModSyncScheduler = ModSyncScheduler(container)..start();
}

class ModSyncScheduler {
  ModSyncScheduler(this._container);

  ProviderContainer _container;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  bool _busy = false;
  bool _disposed = false;
  int _failures = 0;
  Duration? _nextDelayOverride;

  void start() {
    _lifecycle = AppLifecycleListener(
      onResume: () => _schedule(immediate: true),
      onStateChange: (_) => _schedule(immediate: false),
    );
    _schedule(immediate: false);
  }

  void updateContainer(ProviderContainer container) {
    _container = container;
    _failures = 0;
    _schedule(immediate: true);
  }

  void reschedule() {
    _failures = 0;
    _schedule(immediate: false);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _lifecycle?.dispose();
  }

  int get _frequencySeconds =>
      _container.read(sharedPreferencesProvider).getInt(kModSyncFrequencyKey) ??
      kDefaultModSyncSeconds;

  bool get _appActive {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  void _schedule({required bool immediate}) {
    if (_disposed) return;
    _timer?.cancel();
    final frequency = _frequencySeconds;
    if (frequency <= kModSyncManual) return;
    if (!immediate && !_appActive) return;
    final delay = immediate
        ? Duration.zero
        : Duration(seconds: _delaySeconds(frequency));
    _timer = Timer(_nextDelayOverride ?? delay, _tick);
    _nextDelayOverride = null;
  }

  int _delaySeconds(int frequency) {
    if (_failures <= 0) return frequency;
    final multiplier = 1 << math.min(_failures, 4);
    return math.min(300, frequency * multiplier);
  }

  Future<void> _tick() async {
    if (_disposed || _busy) return;
    final frequency = _frequencySeconds;
    if (frequency <= kModSyncManual || !_appActive) {
      _schedule(immediate: false);
      return;
    }
    _busy = true;
    try {
      final prefs = _container.read(sharedPreferencesProvider);
      final retryAt = prefs.getInt(kModRetryAfterAtMsKey) ?? 0;
      final retryWaitMs = retryAt - DateTime.now().millisecondsSinceEpoch;
      if (retryWaitMs > 0) {
        // Honor the server's Retry-After instead of burning sync attempts.
        _nextDelayOverride = Duration(
          milliseconds: retryWaitMs.clamp(1000, 3600000),
        );
        return;
      }
      final restriction = await automaticSyncRestriction(prefs);
      if (restriction != null) {
        // Wi-Fi / charging / battery-saver policy: wait for the next cadence
        // check without counting a failure or firing network requests.
        return;
      }
      final response = await syncModDeviceForContainer(_container);
      if (response == null) {
        _failures = math.min(_failures + 1, 5);
      } else {
        _failures = 0;
        await prefs.remove(kModRetryAfterAtMsKey);
        if (prefs.getBool(kCrossDeviceAutoDownloadKey) == true) {
          await downloadCrossDeviceMissing(_container, syncResponse: response);
        }
      }
    } catch (_) {
      _failures = math.min(_failures + 1, 5);
    } finally {
      _busy = false;
      _schedule(immediate: false);
    }
  }
}
