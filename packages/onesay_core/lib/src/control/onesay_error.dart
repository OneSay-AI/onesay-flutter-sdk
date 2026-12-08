import 'dart:convert';
import 'dart:io';

import 'generated/generated_models.dart';
import 'generated/generated_spec.dart';

/// Structured error returned by the OneSay Control API or client-side validation layers.
final class OneSayError implements Exception {
  const OneSayError({
    required this.code,
    required this.rawCode,
    required this.message,
    this.type = 'sdk',
    this.requestId,
    this.httpStatus,
    this.retryAfterMs,
    required this.isRetryable,
    this.details,
  });

  /// Typed OneSay error code when recognized from the canonical catalog.
  final OneSayErrorCode? code;

  /// Raw wire or SDK error code string.
  final String rawCode;

  /// Human-readable diagnostic message.
  final String message;

  /// Error category/type from the error envelope or SDK namespace.
  final String type;

  /// Correlating request identifier from `error.request_id` or `X-OneSay-Request-ID`.
  final String? requestId;

  /// HTTP status code when the error originated from an HTTP response.
  final int? httpStatus;

  /// Server-advised retry delay in milliseconds (from `Retry-After` or error details).
  final int? retryAfterMs;

  /// Whether retrying the operation may succeed.
  final bool isRetryable;

  /// Optional structured error details payload.
  final Map<String, Object?>? details;

  /// Constructs a [OneSayError] from a decoded canonical [OneSayErrorEnvelope].
  factory OneSayError.fromEnvelope(
    OneSayErrorEnvelope envelope, {
    int? httpStatus,
    String? headerRequestId,
    int? retryAfterMs,
  }) {
    final OneSayErrorDetail detail = envelope.error;
    final String? resolvedRequestId = detail.requestId.isNotEmpty
        ? detail.requestId
        : (headerRequestId != null && headerRequestId.isNotEmpty ? headerRequestId : null);

    int? detailRetryAfterMs;
    final Object? rawRetry = detail.details?['retry_after_ms'];
    if (rawRetry is int && rawRetry >= 0) {
      detailRetryAfterMs = rawRetry;
    } else if (rawRetry is double && rawRetry.isFinite && rawRetry >= 0) {
      detailRetryAfterMs = rawRetry.round();
    }

    return OneSayError(
      code: OneSayErrorCode.fromWireCode(detail.code),
      rawCode: detail.code,
      message: detail.message,
      type: detail.type,
      requestId: resolvedRequestId,
      httpStatus: httpStatus,
      retryAfterMs: retryAfterMs ?? detailRetryAfterMs,
      isRetryable: detail.retryable,
      details: detail.details == null
          ? null
          : Map<String, Object?>.unmodifiable(detail.details!),
    );
  }

  /// Decodes a canonical [OneSayErrorEnvelope] from HTTP error response bytes,
  /// falling back cleanly to a structured transport or protocol error when non-JSON.
  static OneSayError decode({
    required List<int> bodyBytes,
    required int httpStatus,
    String? headerRequestId,
    int? retryAfterMs,
  }) {
    final String? cleanReqId =
        (headerRequestId != null && headerRequestId.isNotEmpty) ? headerRequestId : null;

    if (bodyBytes.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(utf8.decode(bodyBytes));
        if (decoded is Map<String, Object?>) {
          final OneSayErrorEnvelope envelope = OneSayErrorEnvelope.fromJson(decoded);
          return OneSayError.fromEnvelope(
            envelope,
            httpStatus: httpStatus,
            headerRequestId: cleanReqId,
            retryAfterMs: retryAfterMs,
          );
        }
      } on FormatException {
        // Fall through to status-derived error classification.
      }
    }

    if (httpStatus == 429) {
      return OneSayError(
        code: OneSayErrorCode.rateLimited,
        rawCode: OneSayErrorCode.rateLimited.wireCode,
        message: 'OneSay API returned HTTP 429 rate limited.',
        type: 'sdk.http_rate_limited',
        requestId: cleanReqId,
        httpStatus: httpStatus,
        retryAfterMs: retryAfterMs,
        isRetryable: true,
      );
    }

    if (httpStatus >= 500) {
      return OneSayError(
        code: OneSayErrorCode.serviceUnavailable,
        rawCode: OneSayErrorCode.serviceUnavailable.wireCode,
        message: 'OneSay API returned transient HTTP $httpStatus.',
        type: 'sdk.http_transient',
        requestId: cleanReqId,
        httpStatus: httpStatus,
        retryAfterMs: retryAfterMs,
        isRetryable: true,
      );
    }

    return OneSayError(
      code: OneSayErrorCode.messageInvalid,
      rawCode: OneSayErrorCode.messageInvalid.wireCode,
      message: 'OneSay API error response is not a canonical error envelope.',
      type: 'sdk.response_invalid',
      requestId: cleanReqId,
      httpStatus: httpStatus,
      retryAfterMs: retryAfterMs,
      isRetryable: false,
    );
  }

  /// Parses an RFC 9110 `Retry-After` HTTP header value (delta-seconds or IMF-fixdate)
  /// into milliseconds, clamped to `[0, 3_600_000]` (1 hour).
  static int? parseRetryAfterMs(String? headerValue, {DateTime? referenceTime}) {
    if (headerValue == null) return null;
    final String trimmed = headerValue.trim();
    if (trimmed.isEmpty) return null;

    final double? seconds = double.tryParse(trimmed);
    if (seconds != null && seconds.isFinite && seconds >= 0) {
      final double clamped = seconds > 3600.0 ? 3600.0 : seconds;
      return (clamped * 1000.0).round();
    }

    try {
      final DateTime parsedDate = HttpDate.parse(trimmed);
      final DateTime anchor = (referenceTime ?? DateTime.now()).toUtc();
      final int deltaMs = parsedDate.toUtc().difference(anchor).inMilliseconds;
      if (deltaMs <= 0) return 0;
      return deltaMs > 3600000 ? 3600000 : deltaMs;
    } on HttpException {
      return null;
    }
  }

  factory OneSayError.invalidInput(
    String message, {
    OneSayErrorCode code = OneSayErrorCode.messageInvalid,
  }) {
    return OneSayError(
      code: code,
      rawCode: code.wireCode,
      message: message,
      type: 'sdk.invalid_input',
      isRetryable: false,
    );
  }

  factory OneSayError.responseInvalid(
    String message, {
    int? httpStatus,
    String? requestId,
    String type = 'sdk.response_invalid',
  }) {
    return OneSayError(
      code: OneSayErrorCode.messageInvalid,
      rawCode: OneSayErrorCode.messageInvalid.wireCode,
      message: message,
      type: type,
      requestId: requestId,
      httpStatus: httpStatus,
      isRetryable: false,
    );
  }

  factory OneSayError.forbiddenServerCredential([
    String message =
        'Server API keys (osp_*) are forbidden in mobile and client applications. Supply a short-lived user or device bearer token instead.',
  ]) {
    return OneSayError(
      code: OneSayErrorCode.tokenInvalid,
      rawCode: OneSayErrorCode.tokenInvalid.wireCode,
      message: message,
      type: 'sdk.forbidden_server_credential',
      isRetryable: false,
    );
  }

  factory OneSayError.authenticationRequired(String message) {
    return OneSayError(
      code: OneSayErrorCode.authenticationRequired,
      rawCode: OneSayErrorCode.authenticationRequired.wireCode,
      message: message,
      type: 'sdk.auth_required',
      isRetryable: false,
    );
  }

  factory OneSayError.networkUnavailable(
    String message, {
    int? httpStatus,
    String? requestId,
    bool isRetryable = true,
  }) {
    return OneSayError(
      code: OneSayErrorCode.clientNetworkUnavailable,
      rawCode: OneSayErrorCode.clientNetworkUnavailable.wireCode,
      message: message,
      type: 'sdk.network',
      requestId: requestId,
      httpStatus: httpStatus,
      isRetryable: isRetryable,
    );
  }

  factory OneSayError.responseTooLarge({
    required int limitBytes,
    int? httpStatus,
    String? requestId,
  }) {
    return OneSayError(
      code: OneSayErrorCode.messageInvalid,
      rawCode: OneSayErrorCode.messageInvalid.wireCode,
      message: 'OneSay API response exceeded the configured $limitBytes-byte limit.',
      type: 'sdk.response_too_large',
      requestId: requestId,
      httpStatus: httpStatus,
      isRetryable: false,
    );
  }

  factory OneSayError.cancelled({String? requestId}) {
    return OneSayError(
      code: OneSayErrorCode.clientNetworkUnavailable,
      rawCode: OneSayErrorCode.clientNetworkUnavailable.wireCode,
      message: 'OneSay request was cancelled.',
      type: 'sdk.request_cancelled',
      requestId: requestId,
      isRetryable: false,
    );
  }

  @override
  String toString() {
    final List<String> parts = <String>['OneSayError($rawCode): $message'];
    if (httpStatus != null) {
      parts.add('status=$httpStatus');
    }
    if (requestId != null) {
      parts.add('requestId=$requestId');
    }
    if (retryAfterMs != null) {
      parts.add('retryAfterMs=$retryAfterMs');
    }
    return parts.join(' ');
  }
}
