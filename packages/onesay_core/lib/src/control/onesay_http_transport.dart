import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'generated/generated_spec.dart';
import 'onesay_error.dart';

/// Bounded HTTP limits enforced across OneSay Control, RTC admission, and Guest calls.
abstract final class OneSayResponseLimits {
  /// Default upper bound (1 MiB) for general Control API responses.
  static const int controlDefaultMaxBytes = 1048576;

  /// Tight upper bound (64 KiB) for RTC connection admission and anonymous guest call responses.
  static const int rtcAndGuestMaxBytes = 65536;

  /// Default per-request HTTP timeout (applies strictly to Control HTTP, never WebRTC join).
  static const Duration defaultHttpTimeout = Duration(seconds: 15);

  /// Maximum configurable per-request HTTP timeout.
  static const Duration maxHttpTimeout = Duration(seconds: 60);
}

/// Cooperative cancellation token for aborting in-flight Control HTTP requests and preparation sleeps.
final class OneSayCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  /// Whether [cancel] has been triggered.
  bool get isCancelled => _cancelled;

  /// Marks this token cancelled and invokes all registered cancellation listeners immediately.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final List<void Function()> snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final void Function() listener in snapshot) {
      try {
        listener();
      } on Object {
        // Cancellation listeners must not prevent subsequent cleanup handlers.
      }
    }
  }

  /// Registers [listener] to run when cancelled, returning a callback to unregister it.
  /// If already cancelled, [listener] is invoked immediately.
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return _noop;
    }
    _listeners.add(listener);
    return () {
      _listeners.remove(listener);
    };
  }

  static void _noop() {}
}

/// Immutable HTTP request passed to [OneSayHttpTransport].
final class OneSayHttpRequest {
  const OneSayHttpRequest({
    required this.method,
    required this.url,
    this.headers = const <String, String>{},
    this.body,
    this.timeout = OneSayResponseLimits.defaultHttpTimeout,
    this.maxResponseBytes = OneSayResponseLimits.controlDefaultMaxBytes,
    this.cancelToken,
  });

  final OneSayHttpMethod method;
  final Uri url;
  final Map<String, String> headers;
  final Uint8List? body;
  final Duration timeout;
  final int maxResponseBytes;
  final OneSayCancelToken? cancelToken;
}

/// Immutable HTTP response returned by [OneSayHttpTransport].
final class OneSayHttpResponse {
  OneSayHttpResponse({
    required this.statusCode,
    Map<String, String> headers = const <String, String>{},
    Uint8List? body,
  })  : headers = Map<String, String>.unmodifiable(headers),
        body = body ?? Uint8List(0);

  final int statusCode;
  final Map<String, String> headers;
  final Uint8List body;

  /// Case-insensitive HTTP header lookup.
  String? headerValue(String name) {
    final String? direct = headers[name];
    if (direct != null) return direct;
    final String target = name.toLowerCase();
    for (final MapEntry<String, String> entry in headers.entries) {
      if (entry.key.toLowerCase() == target) {
        return entry.value;
      }
    }
    return null;
  }

  /// Canonical correlating request identifier (`X-OneSay-Request-ID`).
  String? get requestId => headerValue(OneSaySpecMetadata.requestIdHeader);

  /// Parsed RFC 9110 `Retry-After` delay in milliseconds, when present.
  int? get retryAfterMs => OneSayError.parseRetryAfterMs(headerValue('Retry-After'));
}

/// Injectable HTTP transport interface for [OneSayControlClient] and [OneSayTokenSourceCore].
/// Custom implementations may adapt platform HTTP clients (including Web fetch) or unit-test mocks.
abstract interface class OneSayHttpTransport {
  Future<OneSayHttpResponse> send(OneSayHttpRequest request);

  /// Releases underlying transport resources if owned by the transport.
  void close({bool force = false});
}

/// Default `dart:io` [HttpClient]-backed HTTP transport that:
/// - Disables automatic HTTP redirects (`followRedirects = false`) to prevent credential forwarding.
/// - Enforces strict streaming response byte bounds before buffering oversized payloads.
/// - Applies per-request timeouts strictly to Control HTTP I/O and honors [OneSayCancelToken].
final class DartIoOneSayTransport implements OneSayHttpTransport {
  DartIoOneSayTransport({HttpClient? httpClient})
      : _client = httpClient ?? _createDefaultClient(),
        _ownsClient = httpClient == null;

  final HttpClient _client;
  final bool _ownsClient;
  bool _closed = false;

  static HttpClient _createDefaultClient() {
    final HttpClient client = HttpClient();
    client.idleTimeout = const Duration(seconds: 5);
    client.connectionTimeout = OneSayResponseLimits.defaultHttpTimeout;
    client.autoUncompress = true;
    return client;
  }

  @override
  Future<OneSayHttpResponse> send(OneSayHttpRequest request) async {
    if (_closed) {
      throw OneSayError.cancelled();
    }
    if (request.maxResponseBytes < 1) {
      throw OneSayError.invalidInput('maxResponseBytes must be >= 1.');
    }
    if (request.timeout <= Duration.zero ||
        request.timeout > OneSayResponseLimits.maxHttpTimeout) {
      throw OneSayError.invalidInput(
        'timeout must be > 0 and <= ${OneSayResponseLimits.maxHttpTimeout.inSeconds}s.',
      );
    }
    final OneSayCancelToken? cancelToken = request.cancelToken;
    if (cancelToken != null && cancelToken.isCancelled) {
      throw OneSayError.cancelled();
    }

    final Stopwatch elapsed = Stopwatch()..start();
    HttpClientRequest? activeRequest;
    StreamSubscription<List<int>>? activeSubscription;
    void Function(Object reason)? abortBody;
    bool timedOut = false;
    Object? abortReason;

    Duration remainingTimeout() {
      final Duration remaining = request.timeout - elapsed.elapsed;
      return remaining.isNegative ? Duration.zero : remaining;
    }

    Timer? timeoutTimer;
    void abortInFlight(Object reason) {
      abortReason ??= reason;
      abortBody?.call(reason);
      try {
        activeRequest?.abort(reason);
      } on Object {
        // Ignore abort races after response completion.
      }
      final StreamSubscription<List<int>>? sub = activeSubscription;
      if (sub != null) {
        unawaited(sub.cancel());
      }
    }

    final void Function() removeCancelListener = cancelToken != null
        ? cancelToken.addListener(() {
            abortInFlight(OneSayError.cancelled());
          })
        : _noop;

    timeoutTimer = Timer(request.timeout, () {
      timedOut = true;
      abortInFlight(
        OneSayError.networkUnavailable(
          'OneSay Control HTTP request timed out after ${request.timeout.inMilliseconds}ms.',
          isRetryable: true,
        ),
      );
    });

    try {
      final Duration remainingOpen = remainingTimeout();
      if (remainingOpen <= Duration.zero) {
        timedOut = true;
        throw OneSayError.networkUnavailable(
          'OneSay Control HTTP request timed out before connecting.',
          isRetryable: true,
        );
      }

      final HttpClientRequest httpRequest = await _client
          .openUrl(request.method.wireValue, request.url)
          .timeout(remainingOpen);
      activeRequest = httpRequest;

      if (cancelToken != null && cancelToken.isCancelled) {
        httpRequest.abort(OneSayError.cancelled());
        throw OneSayError.cancelled();
      }
      if (timedOut) {
        httpRequest.abort();
        throw OneSayError.networkUnavailable(
          'OneSay Control HTTP request timed out after ${request.timeout.inMilliseconds}ms.',
          isRetryable: true,
        );
      }

      // Refuse HTTP redirects so Bearer tokens and guest secrets are never forwarded to another origin.
      httpRequest.followRedirects = false;
      httpRequest.maxRedirects = 0;

      request.headers.forEach((String name, String value) {
        httpRequest.headers.set(name, value, preserveHeaderCase: true);
      });

      final Uint8List? body = request.body;
      if (body != null) {
        httpRequest.contentLength = body.length;
        httpRequest.add(body);
      }

      final Duration remainingResponse = remainingTimeout();
      if (remainingResponse <= Duration.zero) {
        timedOut = true;
        httpRequest.abort();
        throw OneSayError.networkUnavailable(
          'OneSay Control HTTP request timed out waiting for response headers.',
          isRetryable: true,
        );
      }

      final HttpClientResponse httpResponse =
          await httpRequest.close().timeout(remainingResponse);

      final Map<String, String> responseHeaders = <String, String>{};
      httpResponse.headers.forEach((String name, List<String> values) {
        responseHeaders[name] = values.join(', ');
      });

      final String? reqId = _findHeaderCaseInsensitive(
        responseHeaders,
        OneSaySpecMetadata.requestIdHeader,
      );

      // Fail fast BEFORE buffering if declared Content-Length exceeds limit.
      final String? rawContentLength = _findHeaderCaseInsensitive(
        responseHeaders,
        HttpHeaders.contentLengthHeader,
      );
      if (rawContentLength != null) {
        final int? parsedLength = int.tryParse(rawContentLength.trim());
        if (parsedLength == null ||
            parsedLength < 0 ||
            parsedLength > request.maxResponseBytes) {
          final StreamSubscription<List<int>> drain = httpResponse.listen((_) {});
          await drain.cancel();
          throw OneSayError.responseTooLarge(
            limitBytes: request.maxResponseBytes,
            httpStatus: httpResponse.statusCode,
            requestId: reqId,
          );
        }
      }
      if (httpResponse.contentLength > request.maxResponseBytes) {
        final StreamSubscription<List<int>> drain = httpResponse.listen((_) {});
        await drain.cancel();
        throw OneSayError.responseTooLarge(
          limitBytes: request.maxResponseBytes,
          httpStatus: httpResponse.statusCode,
          requestId: reqId,
        );
      }

      // Check cancellation/timeout before starting body streaming to close the post-header race window.
      if (cancelToken != null && cancelToken.isCancelled) {
        final StreamSubscription<List<int>> drain = httpResponse.listen((_) {});
        unawaited(drain.cancel());
        throw OneSayError.cancelled(requestId: reqId);
      }
      if (timedOut || remainingTimeout() <= Duration.zero) {
        timedOut = true;
        final StreamSubscription<List<int>> drain = httpResponse.listen((_) {});
        unawaited(drain.cancel());
        throw OneSayError.networkUnavailable(
          'OneSay Control HTTP request timed out after ${request.timeout.inMilliseconds}ms.',
          requestId: reqId,
          isRetryable: true,
        );
      }

      // Stream response body with strict incremental byte bound to prevent OOM.
      final Completer<Uint8List> bodyCompleter = Completer<Uint8List>();
      abortBody = (Object reason) {
        if (!bodyCompleter.isCompleted) {
          final Object enriched = reason is OneSayError &&
                  reason.requestId == null &&
                  reqId != null
              ? OneSayError(
                  code: reason.code,
                  rawCode: reason.rawCode,
                  message: reason.message,
                  type: reason.type,
                  requestId: reqId,
                  httpStatus: reason.httpStatus ?? httpResponse.statusCode,
                  retryAfterMs: reason.retryAfterMs,
                  isRetryable: reason.isRetryable,
                  details: reason.details,
                )
              : reason;
          bodyCompleter.completeError(enriched);
        }
      };

      final BytesBuilder builder = BytesBuilder(copy: false);
      int totalBytes = 0;

      activeSubscription = httpResponse.listen(
        (List<int> chunk) {
          if (bodyCompleter.isCompleted) return;
          if (cancelToken != null && cancelToken.isCancelled) {
            bodyCompleter.completeError(OneSayError.cancelled(requestId: reqId));
            unawaited(activeSubscription?.cancel());
            return;
          }
          totalBytes += chunk.length;
          if (totalBytes > request.maxResponseBytes) {
            bodyCompleter.completeError(
              OneSayError.responseTooLarge(
                limitBytes: request.maxResponseBytes,
                httpStatus: httpResponse.statusCode,
                requestId: reqId,
              ),
            );
            unawaited(activeSubscription?.cancel());
            return;
          }
          builder.add(chunk);
        },
        onDone: () {
          if (!bodyCompleter.isCompleted) {
            bodyCompleter.complete(builder.takeBytes());
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!bodyCompleter.isCompleted) {
            bodyCompleter.completeError(error, stackTrace);
          }
        },
        cancelOnError: true,
      );

      if (abortReason != null) {
        abortBody(abortReason!);
        unawaited(activeSubscription.cancel());
      }

      final Uint8List responseBytes = await bodyCompleter.future;
      if (cancelToken != null && cancelToken.isCancelled) {
        throw OneSayError.cancelled(requestId: reqId);
      }

      return OneSayHttpResponse(
        statusCode: httpResponse.statusCode,
        headers: responseHeaders,
        body: responseBytes,
      );
    } on OneSayError {
      rethrow;
    } on TimeoutException {
      try {
        activeRequest?.abort();
      } on Object {
        // Ignore abort races.
      }
      if (cancelToken != null && cancelToken.isCancelled) {
        throw OneSayError.cancelled();
      }
      throw OneSayError.networkUnavailable(
        'OneSay Control HTTP request timed out after ${request.timeout.inMilliseconds}ms.',
        isRetryable: true,
      );
    } on Object catch (error) {
      if (cancelToken != null && cancelToken.isCancelled) {
        throw OneSayError.cancelled();
      }
      if (timedOut) {
        throw OneSayError.networkUnavailable(
          'OneSay Control HTTP request timed out after ${request.timeout.inMilliseconds}ms.',
          isRetryable: true,
        );
      }
      throw OneSayError.networkUnavailable(
        'OneSay Control HTTP request failed: $error',
        isRetryable: true,
      );
    } finally {
      elapsed.stop();
      abortBody = null;
      timeoutTimer.cancel();
      removeCancelListener();
      final StreamSubscription<List<int>>? sub = activeSubscription;
      if (sub != null) {
        unawaited(sub.cancel());
      }
    }
  }

  @override
  void close({bool force = false}) {
    if (_closed) return;
    _closed = true;
    if (_ownsClient) {
      _client.close(force: force);
    }
  }

  static String? _findHeaderCaseInsensitive(Map<String, String> headers, String target) {
    final String lower = target.toLowerCase();
    for (final MapEntry<String, String> entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) {
        return entry.value;
      }
    }
    return null;
  }

  static void _noop() {}
}
