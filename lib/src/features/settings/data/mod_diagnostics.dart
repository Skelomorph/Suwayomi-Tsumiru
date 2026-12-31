// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mod_server_api.dart';

/// Compile-time flag for diagnostic test builds (`--dart-define=MOD_DIAGNOSTICS=true`).
/// Normal builds/releases leave this false and the send path is tree-shaken.
const bool kModRemoteDiagnostics = bool.fromEnvironment('MOD_DIAGNOSTICS');

/// Fire-and-forget compact event sent to the mod report endpoint for test builds.
void traceModDiagnostic(
  ProviderContainer container, {
  required String event,
  int? mangaId,
  int? chapterId,
  String detail = '',
}) {
  if (!kModRemoteDiagnostics) return;
  unawaited(
    _sendModDiagnostic(
      container,
      event: event,
      mangaId: mangaId,
      chapterId: chapterId,
      detail: detail,
    ),
  );
}

Future<void> _sendModDiagnostic(
  ProviderContainer container, {
  required String event,
  int? mangaId,
  int? chapterId,
  required String detail,
}) async {
  try {
    final extra = detail.trim();
    var message = extra.isEmpty ? event : '$event $extra';
    if (message.length > 500) message = message.substring(0, 500);
    await reportModFailure(
      container,
      mangaId: mangaId,
      chapterId: chapterId,
      kind: 'diag',
      message: message,
      retry: false,
    );
  } catch (_) {
    // Diagnostics must never affect the app flow.
  }
}
