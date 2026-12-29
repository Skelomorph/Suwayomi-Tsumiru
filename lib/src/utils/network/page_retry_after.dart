// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: page download retry/backoff exception honoring HTTP Retry-After.

import 'retry_after.dart';

/// The server asked the client to slow down (HTTP 429 / explicit Retry-After).
/// The download engine waits at least [retryAfter] before the next attempt.
class PageRetryAfterException implements Exception {
  const PageRetryAfterException(this.retryAfter, {this.statusCode});

  final Duration retryAfter;
  final int? statusCode;

  @override
  String toString() =>
      'PageRetryAfterException(status=$statusCode, retryAfter=${retryAfter.inSeconds}s)';
}

/// Builds the exception for a throttling response, defaulting to 30 seconds
/// when the server does not include a usable Retry-After header.
PageRetryAfterException pageRetryAfterFromResponse(
  int statusCode,
  String? retryAfterHeader,
) => PageRetryAfterException(
  parseRetryAfterDuration(retryAfterHeader) ?? const Duration(seconds: 30),
  statusCode: statusCode,
);
