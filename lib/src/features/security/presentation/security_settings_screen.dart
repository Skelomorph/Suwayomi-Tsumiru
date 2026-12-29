// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: security & privacy settings (app lock, biometrics, recents).

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../widgets/desktop/desktop_top_bar.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../data/app_lock_controller.dart';

class SecuritySettingsScreen extends ConsumerWidget {
  const SecuritySettingsScreen({super.key});

  Future<String?> _promptNewPin(BuildContext context) async {
    final pin = TextEditingController();
    final confirm = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text(context.l10n.modSetPinTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.l10n.modPinRules),
                const SizedBox(height: 12),
                TextField(
                  controller: pin,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: context.l10n.modPinLabel,
                    counterText: '',
                  ),
                ),
                TextField(
                  controller: confirm,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: context.l10n.modPinConfirm,
                    counterText: '',
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error ?? '',
                      style: TextStyle(
                        color: context.theme.colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  MaterialLocalizations.of(dialogContext).cancelButtonLabel,
                ),
              ),
              FilledButton(
                onPressed: () {
                  final p = pin.text.trim();
                  if (!RegExp(r'^\d{4,8}$').hasMatch(p)) {
                    setState(() => error = context.l10n.modPinInvalid);
                    return;
                  }
                  if (p != confirm.text.trim()) {
                    setState(() => error = context.l10n.modPinMismatch);
                    return;
                  }
                  Navigator.pop(dialogContext, p);
                },
                child: Text(context.l10n.save),
              ),
            ],
          );
        },
      ),
    );
    pin.dispose();
    confirm.dispose();
    return result;
  }

  Future<String?> _verifyCurrentPin(
    BuildContext context,
    WidgetRef ref,
    String title,
  ) async {
    final pin = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: pin,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 8,
          decoration: InputDecoration(
            labelText: context.l10n.modPinLabel,
            counterText: '',
          ),
          onSubmitted: (_) => Navigator.pop(dialogContext, true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              MaterialLocalizations.of(dialogContext).okButtonLabel,
            ),
          ),
        ],
      ),
    );
    if (ok != true) {
      pin.dispose();
      return null;
    }
    final value = pin.text.trim();
    final valid = await ref
        .read(appLockProvider.notifier)
        .verifyPin(value);
    pin.dispose();
    if (!valid) {
      if (context.mounted) {
        ref.read(toastProvider)?.showError(context.l10n.modPinIncorrect);
      }
      return null;
    }
    return value;
  }

  Future<void> _toggleLock(
    BuildContext context,
    WidgetRef ref,
    bool enable,
  ) async {
    final controller = ref.read(appLockProvider.notifier);
    if (enable) {
      final pin = await _promptNewPin(context);
      if (pin == null) return;
      final saved = await controller.enableWithPin(pin);
      if (!saved && context.mounted) {
        ref.read(toastProvider)?.showError(context.l10n.modPinSaveFailed);
      }
      return;
    }
    if (!context.mounted) return;
    final pin = await _verifyCurrentPin(
      context,
      ref,
      context.l10n.modDisableLockTitle,
    );
    if (pin == null) return;
    await controller.disableWithPin(pin);
  }

  Future<void> _changePin(BuildContext context, WidgetRef ref) async {
    final current = await _verifyCurrentPin(
      context,
      ref,
      context.l10n.modCurrentPinLabel,
    );
    if (current == null || !context.mounted) return;
    final pin = await _promptNewPin(context);
    if (pin == null) return;
    final saved = await ref.read(appLockProvider.notifier).setPin(pin);
    if (context.mounted) {
      if (saved) {
        ref.read(toastProvider)?.show(context.l10n.modPinChanged);
      } else {
        ref.read(toastProvider)?.showError(context.l10n.modPinSaveFailed);
      }
    }
  }

  Future<void> _toggleBiometric(
    BuildContext context,
    WidgetRef ref,
    bool enable,
  ) async {
    final controller = ref.read(appLockProvider.notifier);
    if (enable) {
      final ok = await controller.authenticateDeviceBiometric();
      if (!ok) return;
    }
    await controller.setBiometricEnabled(enable);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    final topBar = showsMergedTopBar(context);
    final title = Text(context.l10n.modSecurity);
    final scaffold = Scaffold(
      appBar: topBar
          ? null
          : AppBar(leading: detailNavigationBackButton(context), title: title),
      body: Center(
        child: ConstrainedBox(
          constraints: settingsPageConstraints(context),
          child: ListView(
            padding: settingsPagePadding(context),
            children: [
              SettingsGroupHeading(label: context.l10n.modSecurityGroupLock),
              SettingsGroupCard(
                children: [
                  SwitchListTile(
                    title: Text(context.l10n.modAppLockTitle),
                    subtitle: Text(context.l10n.modAppLockSubtitle),
                    value: lock.enabled,
                    onChanged: (v) => _toggleLock(context, ref, v),
                  ),
                  if (lock.enabled) ...[
                    ListTile(
                      title: Text(context.l10n.modChangePin),
                      onTap: () => _changePin(context, ref),
                    ),
                    SwitchListTile(
                      title: Text(context.l10n.modBiometricTitle),
                      subtitle: Text(
                        lock.biometricAvailable
                            ? context.l10n.modBiometricSubtitle
                            : context.l10n.modBiometricUnavailable,
                      ),
                      value: lock.biometricEnabled,
                      onChanged: lock.biometricAvailable
                          ? (v) => _toggleBiometric(context, ref, v)
                          : null,
                    ),
                    ListTile(
                      title: Text(context.l10n.modLockNow),
                      subtitle: Text(context.l10n.modLockNowSubtitle),
                      onTap: () =>
                          ref.read(appLockProvider.notifier).lockNow(),
                    ),
                  ],
                ],
              ),
              SettingsGroupHeading(label: context.l10n.modSecurityGroupPrivacy),
              SettingsGroupCard(
                children: [
                  SwitchListTile(
                    title: Text(context.l10n.modHideRecentsTitle),
                    subtitle: Text(context.l10n.modHideRecentsSubtitle),
                    value: lock.hideRecents,
                    onChanged: lock.enabled
                        ? (v) => ref
                              .read(appLockProvider.notifier)
                              .setHideRecents(v)
                        : null,
                  ),
                  const ListTile(
                    leading: Icon(Icons.privacy_tip_outlined),
                    title: Text('Tsumiru Mod'),
                    subtitle: Text(
                      'PIN and biometric data stay on this device. '
                      'The lock screen hides app content when locked, and '
                      'blocks screenshots/recents preview where supported.',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }
}
