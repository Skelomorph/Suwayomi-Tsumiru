// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/widgets.dart';

import '../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import 'graphql/__generated__/fragment.graphql.dart';

typedef DownloadUpdatesDto = Fragment$DownloadUpdatesDto;

typedef DownloadUpdateDto = Fragment$DownloadUpdateDto;

typedef DownloadDto = Fragment$DownloadDto;

typedef DownloaderState = Enum$DownloaderState;

typedef DownloadState = Enum$DownloadState;

typedef DownloadUpdateType = Enum$DownloadUpdateType;

extension DownloadStateExt on DownloadState {
  String toLocale(BuildContext context) => switch (this) {
        Enum$DownloadState.QUEUED => context.l10n.queued,
        Enum$DownloadState.DOWNLOADING => context.l10n.downloading,
        Enum$DownloadState.FINISHED => context.l10n.finished,
        Enum$DownloadState.ERROR => context.l10n.error,
        Enum$DownloadState.$unknown => throw UnimplementedError(),
      };
}

extension DownloadDtoExt on DownloadDto {
  String toDisplayName(BuildContext context) => switch (state) {
        Enum$DownloadState.DOWNLOADING => "${((progress) * 100).toInt()}%",
        Enum$DownloadState.ERROR =>
          "${state.toLocale(context)} (${tries.padLeft()})",
        Enum$DownloadState.QUEUED ||
        Enum$DownloadState.FINISHED =>
          state.toLocale(context),
        Enum$DownloadState.$unknown => throw UnimplementedError(),
      };
}

class PausedSourceSummary {
  const PausedSourceSummary({
    required this.sourceId,
    this.sourceName,
    required this.pausedAt,
    required this.pausedUntil,
    this.pendingCount = 0,
    this.setBy,
    this.reason,
  });

  final String sourceId;
  final String? sourceName;
  final String pausedAt;
  final String pausedUntil;
  final int pendingCount;
  final String? setBy;
  final String? reason;

  DateTime? get pausedUntilDate => DateTime.tryParse(pausedUntil);

  String get displayName =>
      (sourceName?.trim().isNotEmpty ?? false) ? sourceName!.trim() : sourceId;
}

class ParkedSourceSummary {
  const ParkedSourceSummary({
    required this.sourceId,
    this.sourceName,
    this.kind,
    this.errorCode,
    this.message,
    required this.until,
    this.untilMs = 0,
    this.status = 0,
  });

  final String sourceId;
  final String? sourceName;
  final String? kind;
  final String? errorCode;
  final String? message;
  final String until;
  final int untilMs;
  final int status;

  DateTime? get untilDate => DateTime.tryParse(until);

  String get displayName =>
      (sourceName?.trim().isNotEmpty ?? false) ? sourceName!.trim() : sourceId;
}

class DownloadQueueSummaryData {
  const DownloadQueueSummaryData({
    required this.state,
    required this.totalCount,
    required this.active,
    this.pendingCount = 0,
    this.pausedSources = const [],
    this.parkedSources = const [],
    this.activeChapterTotals = const {},
  });

  final DownloaderState state;
  final int totalCount;
  final List<DownloadDto> active;
  final int pendingCount;
  final List<PausedSourceSummary> pausedSources;
  final List<ParkedSourceSummary> parkedSources;

  /// Active manga id -> total chapter count, used for downloaded/total progress.
  final Map<int, int> activeChapterTotals;
}
