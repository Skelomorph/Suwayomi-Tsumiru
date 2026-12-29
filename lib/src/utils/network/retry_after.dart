// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: HTTP Retry-After parsing shared by mod sync and page downloads.

import 'dart:io';

/// Parses an HTTP `Retry-After` header (seconds or HTTP-date) into a delay.
/// Returns null when the header is missing or malformed. The result is clamped
/// to [Duration.zero]..[maxDelay] so a bad header cannot stall work forever.
Duration? parseRetryAfterDuration(
  String? header, {
  DateTime? now,
  Duration maxDelay = const Duration(hours: 1),
}) {
  if (header == null) return null;
  final raw = header.trim();
  if (raw.isEmpty) return null;
  final seconds = int.tryParse(raw);
  if (seconds != null) {
    final clamped = seconds < 0 ? 0 : seconds;
    final delay = Duration(seconds: clamped);
    return delay > maxDelay ? maxDelay : delay;
  }
  try {
    final at = HttpDate.parse(raw).toUtc();
    final delta = at.difference((now ?? DateTime.now()).toUtc());
    if (delta.isNegative) return Duration.zero;
    return delta > maxDelay ? maxDelay : delta;
  } catch (_) {
    return null;
  }
}
