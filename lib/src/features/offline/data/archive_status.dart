// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: poll server archive availability so clients can warn when archived chapters
// are waiting instead of being fetched from online sources.

import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../settings/data/mod_server_api.dart';

const kArchiveStatusRefreshInterval = Duration(seconds: 15);

/// Polls `/api/v1/mod/archive/status`; yields null when unsupported/unreachable.
final archiveStatusProvider =
    StreamProvider.autoDispose<ModArchiveStatus?>((ref) {
      final controller = StreamController<ModArchiveStatus?>();
      Timer? timer;
      var disposed = false;

      Future<void> poll() async {
        if (disposed) return;
        final raw = await fetchModArchiveStatus(ref);
        if (disposed) return;
        controller.add(ModArchiveStatus.fromResponse(raw));
        timer = Timer(kArchiveStatusRefreshInterval, poll);
      }

      ref.onDispose(() {
        disposed = true;
        timer?.cancel();
        unawaited(controller.close());
      });
      unawaited(poll());
      return controller.stream;
    });
