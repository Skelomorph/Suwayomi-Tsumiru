// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: app lock overlay, privacy cover, lock screen.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/app_constants.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../data/app_lock_controller.dart';

class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  bool _cover = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider);
    if (!lock.enabled) {
      if (_cover) setState(() => _cover = false);
      return;
    }
    switch (state) {
      case AppLifecycleState.inactive:
        if (!_cover) setState(() => _cover = true);
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (!_cover) setState(() => _cover = true);
        ref.read(appLockProvider.notifier).lockNow();
      case AppLifecycleState.resumed:
        if (_cover) setState(() => _cover = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    if (!lock.initialized) {
      return ColoredBox(
        color: context.theme.colorScheme.surface,
        child: const SizedBox.expand(),
      );
    }
    if (!lock.enabled) return widget.child;

    final showLock = lock.locked;
    final showCover = showLock || _cover;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: showCover,
          child: TickerMode(enabled: !showCover, child: widget.child),
        ),
        if (showLock)
          Positioned.fill(child: _LockScreen(key: const ValueKey('lock')))
        else if (showCover)
          Positioned.fill(
            child: ColoredBox(color: context.theme.colorScheme.surface),
          ),
      ],
    );
  }
}

class _LockScreen extends ConsumerStatefulWidget {
  const _LockScreen({super.key});

  @override
  ConsumerState<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<_LockScreen> {
  final _pin = TextEditingController();
  bool _error = false;
  bool _busy = false;
  bool _biometricTried = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometricOnce());
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _tryBiometricOnce() async {
    if (_biometricTried || !mounted) return;
    final lock = ref.read(appLockProvider);
    if (!lock.biometricEnabled) return;
    _biometricTried = true;
    await ref.read(appLockProvider.notifier).authenticateBiometric();
  }

  Future<void> _submitPin() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    final ok = await ref
        .read(appLockProvider.notifier)
        .unlockWithPin(_pin.text.trim());
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _busy = false;
        _error = true;
        _pin.clear();
      });
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    return Material(
      color: context.theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 56,
                    color: context.theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    kAppName,
                    style: context.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.modAppLockedSubtitle,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _pin,
                    autofocus: !lock.biometricEnabled,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: context.l10n.modPinLabel,
                      errorText: _error ? context.l10n.modPinIncorrect : null,
                      counterText: '',
                    ),
                    onSubmitted: (_) => _submitPin(),
                  ),
                  if (lock.storageUnavailable) ...[
                    const SizedBox(height: 8),
                    Text(
                      context.l10n.modPinStorageUnavailable,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.theme.colorScheme.error,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              await ref
                                  .read(appLockProvider.notifier)
                                  .retryStorageRead();
                              if (mounted) {
                                setState(() {
                                  _error = false;
                                });
                              }
                            },
                      icon: const Icon(Icons.refresh),
                      label: Text(context.l10n.modRetry),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy ? null : _submitPin,
                      child: Text(context.l10n.modUnlock),
                    ),
                  ),
                  if (lock.biometricEnabled) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () => ref
                                .read(appLockProvider.notifier)
                                .authenticateBiometric(),
                      icon: const Icon(Icons.fingerprint),
                      label: Text(context.l10n.modUnlockBiometric),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
