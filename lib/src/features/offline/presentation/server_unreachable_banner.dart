// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../data/server_reachability.dart';

// Inline placement avoids competing with the re-auth banner for ScaffoldMessenger.
class ServerUnreachableBanner extends ConsumerStatefulWidget {
  const ServerUnreachableBanner({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  ConsumerState<ServerUnreachableBanner> createState() =>
      _ServerUnreachableBannerState();
}

class _ServerUnreachableBannerState
    extends ConsumerState<ServerUnreachableBanner> {
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scheduleAutoRetry(
        ref.read(serverUnreachableProvider) &&
            !ref.read(viewOfflineNowProvider),
      );
    });
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  void _scheduleAutoRetry(bool active) {
    _retryTimer?.cancel();
    if (!active) return;
    _retryTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      if (WidgetsBinding.instance.lifecycleState != null &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      if (!ref.read(serverUnreachableProvider)) return;
      _goOnline();
    });
  }

  void _goOnline() {
    ref.read(viewOfflineNowProvider.notifier).set(false);
    ref.read(serverUnreachableProvider.notifier).set(false);
    widget.onRetry?.call();
  }

  @override
  Widget build(BuildContext context) {
    final unreachable = ref.watch(serverUnreachableProvider);
    // View offline persists after another request clears the outage flag; keep a route back online.
    final viewingOffline = ref.watch(viewOfflineNowProvider);
    ref.listen<bool>(
      serverUnreachableProvider,
      (_, next) => _scheduleAutoRetry(next && !viewingOffline),
    );
    ref.listen<bool>(
      viewOfflineNowProvider,
      (_, next) => _scheduleAutoRetry(unreachable && !next),
    );
    if (!unreachable && !viewingOffline) return const SizedBox.shrink();

    if (!unreachable) {
      return MaterialBanner(
        content: Text(context.l10n.offlineViewBannerTitle),
        leading: const Icon(FluentIcons.cloud_off_24_regular),
        actions: [
          TextButton(
            onPressed: _goOnline,
            child: Text(context.l10n.offlineViewGoOnline),
          ),
        ],
      );
    }

    return MaterialBanner(
      content: Text(context.l10n.serverUnreachableTitle),
      leading: const Icon(FluentIcons.cloud_off_24_regular),
      actions: [
        TextButton(
          onPressed: () => const ConnectionRoute().push(context),
          child: Text(context.l10n.serverUnreachableAction),
        ),
        TextButton(onPressed: _goOnline, child: Text(context.l10n.refresh)),
      ],
    );
  }
}
