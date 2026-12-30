// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: offers a safe trim action when the pending on-device queue exceeds its cap.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../data/offline_active_downloads.dart';
import '../data/offline_download_providers.dart';

class OfflineQueueTrimBanner extends ConsumerWidget {
  const OfflineQueueTrimBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(offlineQueueLimitProvider).value;
    if (status == null || !status.overflow) return const SizedBox.shrink();
    final colors = context.theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    FluentIcons.arrow_download_24_regular,
                    size: 20,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      context.l10n.modQueueTrimBanner(
                        status.pending,
                        status.maxQueued,
                      ),
                      style: context.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () async {
                    final confirmed =
                        await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(context.l10n.modQueueTrimTitle),
                            content: Text(context.l10n.modQueueTrimMessage),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(ctx.l10n.cancel),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: Text(ctx.l10n.modQueueTrimAction),
                              ),
                            ],
                          ),
                        ) ??
                        false;
                    if (!confirmed || !context.mounted) return;
                    try {
                      final removed = await trimOfflineQueueToLimit(ref);
                      if (!context.mounted) return;
                      ref
                          .read(toastProvider)
                          ?.show(context.l10n.modQueueTrimDone(removed));
                    } catch (error) {
                      if (!context.mounted) return;
                      ref.read(toastProvider)?.showError('$error');
                    }
                  },
                  child: Text(context.l10n.modQueueTrimAction),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
