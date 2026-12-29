// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: per-series overrides dialog.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../global_providers/global_providers.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../offline/data/background/background_schedule.dart';
import '../../offline/data/background/catchup_spec_writer.dart';
import '../data/manga_overrides.dart';

Future<void> showMangaOverridesDialog(
  BuildContext context,
  WidgetRef ref, {
  required int mangaId,
  required String title,
}) async {
  final prefs = ref.read(sharedPreferencesProvider);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(dialogContext.l10n.modMangaOverridesTitle),
      content: StatefulBuilder(
        builder: (context, setState) {
          final ov = mangaOverridesFor(prefs, mangaId);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: context.textTheme.titleSmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.modMuteNotificationsTitle),
                subtitle: Text(context.l10n.modMuteNotificationsSubtitle),
                value: ov.muteNotifications,
                onChanged: (v) async {
                  await writeMangaOverride(
                    prefs,
                    mangaId,
                    muteNotifications: v,
                  );
                  setState(() {});
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.modBackgroundDownloadsTitle),
                subtitle: Text(context.l10n.modBackgroundDownloadsSubtitle),
                value: ov.backgroundDownloads,
                onChanged: (v) async {
                  await writeMangaOverride(
                    prefs,
                    mangaId,
                    backgroundDownloads: v,
                  );
                  try {
                    await writeCatchupWorkSpec(ref.read);
                    await reconcileBackgroundSchedule();
                  } catch (_) {}
                  setState(() {});
                },
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.modReaderOverridesNote,
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(MaterialLocalizations.of(dialogContext).okButtonLabel),
        ),
      ],
    ),
  );
}
