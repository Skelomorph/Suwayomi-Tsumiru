// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: visible banner when the server archive is unavailable and archived chapters
// are waiting instead of being re-fetched from sources.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../data/archive_status.dart';

class ArchiveUnavailableBanner extends ConsumerWidget {
  const ArchiveUnavailableBanner({super.key, this.insetTop = false});

  final bool insetTop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(archiveStatusProvider).value;
    if (status == null || !status.showWarning) {
      return const SizedBox.shrink();
    }
    final reason = status.reason;
    return SafeArea(
      top: insetTop,
      bottom: false,
      child: MaterialBanner(
        leading: const Icon(FluentIcons.cloud_off_24_regular),
        content: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.archiveUnavailableTitle),
              Text(context.l10n.archiveUnavailableBody),
              if (reason != null) Text(context.l10n.archiveUnavailableReason(reason)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => ref.invalidate(archiveStatusProvider),
            child: Text(context.l10n.retry),
          ),
        ],
      ),
    );
  }
}
