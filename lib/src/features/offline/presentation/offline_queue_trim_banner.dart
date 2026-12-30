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
    return MaterialBanner(
      leading: const Icon(FluentIcons.arrow_download_24_regular),
      content: Text(
        context.l10n.modQueueTrimBanner(status.pending, status.maxQueued),
      ),
      actions: [
        TextButton(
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
            final removed = await trimOfflineQueueToLimit(ref);
            if (!context.mounted) return;
            ref.read(toastProvider)?.show(context.l10n.modQueueTrimDone(removed));
          },
          child: Text(context.l10n.modQueueTrimAction),
        ),
      ],
    );
  }
}
