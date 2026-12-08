import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'generated/generated_models.dart';
import 'generated/generated_spec.dart';
import 'onesay_error.dart';
import 'onesay_hardware_pairing.dart';
import 'onesay_http_transport.dart';
import 'onesay_idempotency.dart';

/// Async provider supplying a short-lived user, app, or device bearer access token.
/// Must NEVER return a server-only `osp_*` API key.
typedef OneSayTokenProvider = FutureOr<String> Function();

/// Client-side credential safety guard preventing server-only `osp_*` API secrets
/// from ever being embedded in mobile, desktop, or browser client applications.
abstract final class OneSayCredentialGuard {
  static final RegExp _leadingBearer = RegExp(r'^bearer\s+', caseSensitive: false);
  static final RegExp _anyWhitespace = RegExp(r'\s');

  /// Returns `true` when [raw] looks like a server-only `osp_*` credential (including `Bearer osp_*`).
  static bool isForbiddenServerApiKey(String raw) {
    final String stripped = raw.trim().replaceFirst(_leadingBearer, '').trim();
    final String lower = stripped.toLowerCase();
    if (lower.startsWith('osp_')) {
      return true;
    }
    for (final String prefix in OneSaySpecMetadata.forbiddenClientCredentialPrefixes) {
      if (lower.startsWith(prefix.toLowerCase())) {
        return true;
      }
    }
    return false;
  }

  /// Validates that [raw] is a non-empty short-lived client bearer token with no leading
  /// `Bearer ` scheme prefix, no internal whitespace or control characters, and no
  /// forbidden `osp_*` server secret prefix.
  static String validateClientBearerToken(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw OneSayError.authenticationRequired('Bearer token provider returned an empty credential.');
    }
    if (isForbiddenServerApiKey(trimmed)) {
      throw OneSayError.forbiddenServerCredential();
    }
    if (_leadingBearer.hasMatch(trimmed)) {
      throw OneSayError.invalidInput(
        'Pass the raw bearer token without a leading "Bearer " prefix.',
        code: OneSayErrorCode.tokenInvalid,
      );
    }
    if (_anyWhitespace.hasMatch(trimmed)) {
      throw OneSayError.invalidInput(
        'Bearer token must not contain whitespace characters.',
        code: OneSayErrorCode.tokenInvalid,
      );
    }
    for (int i = 0; i < trimmed.length; i++) {
      final int code = trimmed.codeUnitAt(i);
      if (code < 0x21 || code == 0x7F) {
        throw OneSayError.invalidInput(
          'Bearer token contains invalid control characters.',
          code: OneSayErrorCode.tokenInvalid,
        );
      }
    }
    return trimmed;
  }
}

/// Authentication strategy for [OneSayControlClient].
sealed class OneSayAuthConfig {
  const OneSayAuthConfig();

  /// Anonymous mode for unauthenticated guest endpoints (`/v1/agent-calls/*`).
  const factory OneSayAuthConfig.anonymous() = OneSayAnonymousAuth;

  /// Static short-lived user or application bearer token (rejects `osp_*` immediately).
  factory OneSayAuthConfig.staticBearerToken(String token) = OneSayStaticBearerAuth;

  /// Dynamic short-lived user or application bearer token provider (rejects `osp_*` on every call).
  const factory OneSayAuthConfig.bearerTokenProvider(OneSayTokenProvider tokenProvider) =
      OneSayBearerTokenProviderAuth;

  /// Static short-lived Device-principal bearer token (rejects `osp_*` immediately; never sends `OneSay-Registry-Digest`).
  factory OneSayAuthConfig.deviceStaticBearerToken(String token) = OneSayDeviceStaticBearerAuth;

  /// Dynamic short-lived Device-principal bearer token provider (rejects `osp_*` on every call; never sends `OneSay-Registry-Digest`).
  const factory OneSayAuthConfig.deviceBearerTokenProvider(OneSayTokenProvider tokenProvider) =
      OneSayDeviceBearerTokenProviderAuth;
}

final class OneSayAnonymousAuth extends OneSayAuthConfig {
  const OneSayAnonymousAuth();
}

final class OneSayStaticBearerAuth extends OneSayAuthConfig {
  OneSayStaticBearerAuth(String token)
      : token = OneSayCredentialGuard.validateClientBearerToken(token);

  final String token;
}

final class OneSayBearerTokenProviderAuth extends OneSayAuthConfig {
  const OneSayBearerTokenProviderAuth(this.tokenProvider);

  final OneSayTokenProvider tokenProvider;
}

final class OneSayDeviceStaticBearerAuth extends OneSayAuthConfig {
  OneSayDeviceStaticBearerAuth(String token)
      : token = OneSayCredentialGuard.validateClientBearerToken(token);

  final String token;
}

final class OneSayDeviceBearerTokenProviderAuth extends OneSayAuthConfig {
  const OneSayDeviceBearerTokenProviderAuth(this.tokenProvider);

  final OneSayTokenProvider tokenProvider;
}

/// Typed wrapper pairing a decoded response payload with HTTP status and `X-OneSay-Request-ID`.
final class OneSayResponse<T> {
  OneSayResponse({
    required this.value,
    required this.statusCode,
    required this.requestId,
    required Map<String, String> headers,
  }) : headers = Map<String, String>.unmodifiable(headers);

  final T value;
  final int statusCode;
  final String? requestId;
  final Map<String, String> headers;
}

/// Result of `POST /v1/rtc/connections`: either immediate 200/201 admission or 202 room preparation.
sealed class OneSayRtcConnectionCreateResult {
  const OneSayRtcConnectionCreateResult();
}

final class OneSayRtcConnectionAdmitted extends OneSayRtcConnectionCreateResult {
  const OneSayRtcConnectionAdmitted(this.admission);

  final RTCConnectionAdmissionResource admission;
}

final class OneSayRtcConnectionPreparing extends OneSayRtcConnectionCreateResult {
  const OneSayRtcConnectionPreparing(this.preparation);

  final RTCRoomPreparationAcceptedResource preparation;
}

/// Result of `POST /v1/devices/{device_id}/agent-calls`: either immediate 200/201 active call or 202 preparation.
sealed class OneSayDeviceAgentCallStartResult {
  const OneSayDeviceAgentCallStartResult();
}

final class OneSayDeviceAgentCallStarted extends OneSayDeviceAgentCallStartResult {
  const OneSayDeviceAgentCallStarted(this.call);

  final DeviceAgentCallResource call;
}

final class OneSayDeviceAgentCallPreparing extends OneSayDeviceAgentCallStartResult {
  const OneSayDeviceAgentCallPreparing(this.preparation);

  final RTCRoomPreparationAcceptedResource preparation;
}

/// Public-safe Dart 3 Control API client built directly on generated OpenAPI operation descriptors and models.
final class OneSayControlClient {
  static const Set<String> _reservedExtraHeaders = <String>{
    'authorization',
    'idempotency-key',
    'onesay-registry-digest',
    'onesay-delegation-id',
    'content-type',
    'accept',
    'host',
  };

  static final Set<String> _legacyConsentProtocolDigests = OneSayContractProtocol.values
      .where((OneSayContractProtocol p) => p.version <= 5)
      .map((OneSayContractProtocol p) => p.registryDigest)
      .toSet();

  static final String _legacyForbiddenDomain = <String>['onesay', 'io'].join('.');

  /// Creates a [OneSayControlClient].
  /// Immediately rejects server-only `osp_*` credentials in static auth modes,
  /// non-loopback `http://` base URLs, retired legacy domains, and unserved or mismatched protocol declarations.
  OneSayControlClient({
    this.environment = OneSayEnvironment.production,
    this.auth = const OneSayAnonymousAuth(),
    OneSayHttpTransport? transport,
    this.contractProtocol,
    String? registryDigest,
    this.defaultTimeout = OneSayResponseLimits.defaultHttpTimeout,
    this.defaultMaxResponseBytes = OneSayResponseLimits.controlDefaultMaxBytes,
  })  : _ownsTransport = transport == null,
        transport = transport ?? DartIoOneSayTransport(),
        registryDigest = _resolveProtocolDigest(
          contractProtocol: contractProtocol,
          registryDigest: registryDigest,
        ) {
    _validateEnvironmentBaseUrl(environment.baseUrl);
    if (defaultTimeout <= Duration.zero ||
        defaultTimeout > OneSayResponseLimits.maxHttpTimeout) {
      throw OneSayError.invalidInput(
        'defaultTimeout must be > 0 and <= ${OneSayResponseLimits.maxHttpTimeout.inSeconds}s.',
      );
    }
    if (defaultMaxResponseBytes < 1) {
      throw OneSayError.invalidInput('defaultMaxResponseBytes must be >= 1.');
    }
    final OneSayAuthConfig currentAuth = auth;
    if (currentAuth is OneSayStaticBearerAuth) {
      OneSayCredentialGuard.validateClientBearerToken(currentAuth.token);
    } else if (currentAuth is OneSayDeviceStaticBearerAuth) {
      OneSayCredentialGuard.validateClientBearerToken(currentAuth.token);
    }
  }

  /// Convenience constructor using a static short-lived user/app bearer token (rejects `osp_*`).
  factory OneSayControlClient.withBearerToken({
    OneSayEnvironment environment = OneSayEnvironment.production,
    required String bearerToken,
    OneSayHttpTransport? transport,
    OneSayContractProtocol? contractProtocol,
    String? registryDigest,
    Duration defaultTimeout = OneSayResponseLimits.defaultHttpTimeout,
    int defaultMaxResponseBytes = OneSayResponseLimits.controlDefaultMaxBytes,
  }) {
    return OneSayControlClient(
      environment: environment,
      auth: OneSayAuthConfig.staticBearerToken(bearerToken),
      transport: transport,
      contractProtocol: contractProtocol,
      registryDigest: registryDigest,
      defaultTimeout: defaultTimeout,
      defaultMaxResponseBytes: defaultMaxResponseBytes,
    );
  }

  /// Convenience constructor using an async short-lived bearer token provider (rejects `osp_*` on every call).
  factory OneSayControlClient.withTokenProvider({
    OneSayEnvironment environment = OneSayEnvironment.production,
    required OneSayTokenProvider tokenProvider,
    OneSayHttpTransport? transport,
    OneSayContractProtocol? contractProtocol,
    String? registryDigest,
    Duration defaultTimeout = OneSayResponseLimits.defaultHttpTimeout,
    int defaultMaxResponseBytes = OneSayResponseLimits.controlDefaultMaxBytes,
  }) {
    return OneSayControlClient(
      environment: environment,
      auth: OneSayAuthConfig.bearerTokenProvider(tokenProvider),
      transport: transport,
      contractProtocol: contractProtocol,
      registryDigest: registryDigest,
      defaultTimeout: defaultTimeout,
      defaultMaxResponseBytes: defaultMaxResponseBytes,
    );
  }

  /// Convenience constructor for anonymous guest operations (`/v1/agent-calls/*`).
  factory OneSayControlClient.anonymous({
    OneSayEnvironment environment = OneSayEnvironment.production,
    OneSayHttpTransport? transport,
    Duration defaultTimeout = OneSayResponseLimits.defaultHttpTimeout,
    int defaultMaxResponseBytes = OneSayResponseLimits.controlDefaultMaxBytes,
  }) {
    return OneSayControlClient(
      environment: environment,
      auth: const OneSayAnonymousAuth(),
      transport: transport,
      defaultTimeout: defaultTimeout,
      defaultMaxResponseBytes: defaultMaxResponseBytes,
    );
  }

  /// Convenience constructor for Device-principal operations (never sends `OneSay-Registry-Digest`).
  factory OneSayControlClient.forDevice({
    OneSayEnvironment environment = OneSayEnvironment.production,
    required OneSayTokenProvider deviceAccessTokenProvider,
    OneSayHttpTransport? transport,
    Duration defaultTimeout = OneSayResponseLimits.defaultHttpTimeout,
    int defaultMaxResponseBytes = OneSayResponseLimits.controlDefaultMaxBytes,
  }) {
    return OneSayControlClient(
      environment: environment,
      auth: OneSayAuthConfig.deviceBearerTokenProvider(deviceAccessTokenProvider),
      transport: transport,
      defaultTimeout: defaultTimeout,
      defaultMaxResponseBytes: defaultMaxResponseBytes,
    );
  }

  final OneSayEnvironment environment;
  final OneSayAuthConfig auth;
  final OneSayHttpTransport transport;
  final OneSayContractProtocol? contractProtocol;
  final String? registryDigest;
  final Duration defaultTimeout;
  final int defaultMaxResponseBytes;
  final bool _ownsTransport;

  /// Closes the default internal [OneSayHttpTransport] if created by this client.
  void close({bool force = false}) {
    if (_ownsTransport) {
      transport.close(force: force);
    }
  }

  // ---------------------------------------------------------------------------
  // Generic execution across all generated OpenAPI operations
  // ---------------------------------------------------------------------------

  /// Executes any generated [OneSayOperationId] and decodes the JSON object response via [fromJson].
  Future<OneSayResponse<T>> executeJson<T>({
    required OneSayOperationId operation,
    required T Function(Map<String, Object?> json) fromJson,
    Map<String, String> pathParams = const <String, String>{},
    Map<String, String> query = const <String, String>{},
    Map<String, Object?>? body,
    String? idempotencyKey,
    String? delegationId,
    String? registryDigest,
    Map<String, String> extraHeaders = const <String, String>{},
    int? maxResponseBytes,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final Uint8List? encodedBody = body == null ? null : _encodeJsonBody(body);
    final OneSayHttpResponse raw = await executeRaw(
      operation: operation,
      pathParams: pathParams,
      query: query,
      bodyBytes: encodedBody,
      idempotencyKey: idempotencyKey,
      delegationId: delegationId,
      registryDigest: registryDigest,
      extraHeaders: extraHeaders,
      maxResponseBytes: maxResponseBytes,
      timeout: timeout,
      cancelToken: cancelToken,
    );
    final T decoded = _decodeJsonResponse(raw, fromJson);
    return OneSayResponse<T>(
      value: decoded,
      statusCode: raw.statusCode,
      requestId: raw.requestId,
      headers: raw.headers,
    );
  }

  /// Low-level executor returning raw validated HTTP response bytes.
  Future<OneSayHttpResponse> executeRaw({
    required OneSayOperationId operation,
    Map<String, String> pathParams = const <String, String>{},
    Map<String, String> query = const <String, String>{},
    Uint8List? bodyBytes,
    String? idempotencyKey,
    String? delegationId,
    String? registryDigest,
    Map<String, String> extraHeaders = const <String, String>{},
    int? maxResponseBytes,
    Duration? timeout,
    Set<int>? acceptedStatusCodes,
    OneSayCancelToken? cancelToken,
  }) async {
    final OneSayOperationSpec spec = operation.spec;
    final Uri resolvedUrl = _buildUrl(spec: spec, pathParams: pathParams, query: query);
    final int effectiveMaxBytes = maxResponseBytes ?? defaultMaxResponseBytes;
    final Duration effectiveTimeout = timeout ?? defaultTimeout;

    if (effectiveMaxBytes < 1) {
      throw OneSayError.invalidInput('maxResponseBytes must be >= 1.');
    }
    if (effectiveTimeout <= Duration.zero ||
        effectiveTimeout > OneSayResponseLimits.maxHttpTimeout) {
      throw OneSayError.invalidInput(
        'timeout must be > 0 and <= ${OneSayResponseLimits.maxHttpTimeout.inSeconds}s.',
      );
    }

    final Map<String, String> headers = <String, String>{
      'Accept': 'application/json',
    };

    // Authorization header: strictly omitted on anonymous and provisioning-code endpoints.
    switch (spec.auth) {
      case OneSayAuthMode.anonymous:
      case OneSayAuthMode.provisioningCode:
        break;
      case OneSayAuthMode.bearer:
      case OneSayAuthMode.deviceSecret:
        final String token = await _resolveBearerToken(operation);
        headers['Authorization'] = 'Bearer $token';
    }

    // Canonical Idempotency-Key header.
    switch (spec.idempotency) {
      case OneSayIdempotencyMode.required_:
        final String key = idempotencyKey ?? OneSayIdempotency.generate();
        headers[OneSaySpecMetadata.idempotencyKeyHeader] = OneSayIdempotency.validate(key);
      case OneSayIdempotencyMode.optional:
      case OneSayIdempotencyMode.none:
        if (idempotencyKey != null) {
          headers[OneSaySpecMetadata.idempotencyKeyHeader] =
              OneSayIdempotency.validate(idempotencyKey);
        }
    }

    // Canonical OneSay-Delegation-Id header.
    if (delegationId != null) {
      final String trimmedDelegation = delegationId.trim();
      if (trimmedDelegation.isEmpty) {
        throw OneSayError.invalidInput(
          '${OneSaySpecMetadata.delegationIdHeader} must not be empty.',
        );
      }
      if (_hasControlChars(trimmedDelegation)) {
        throw OneSayError.invalidInput(
          '${OneSaySpecMetadata.delegationIdHeader} contains control characters.',
        );
      }
      headers[OneSaySpecMetadata.delegationIdHeader] = trimmedDelegation;
    }

    // Canonical OneSay-Registry-Digest header:
    // 1. NEVER sent on Device principals or Device-principal operations (`spec.isDevicePrincipal`).
    // 2. Sent ONLY on operations with `spec.admitsRegistryDigest == true`.
    // 3. NEVER auto-attached for unserved protocols (e.g. unserved Protocol 7 pairing ops).
    // 4. For anonymous operations, NEVER auto-attached from ambient client config unless
    //    explicitly requested or required by a served minimum protocol > sdkContractProtocol (e.g. v6 consent).
    final bool isDeviceOp = _isDevicePrincipalExecution(spec);
    if (isDeviceOp) {
      if (registryDigest != null) {
        throw OneSayError.invalidInput(
          "Device-principal operation '${operation.wireId}' must not send ${OneSaySpecMetadata.registryDigestHeader}.",
        );
      }
    } else if (registryDigest != null) {
      if (!spec.admitsRegistryDigest) {
        throw OneSayError.invalidInput(
          "Operation '${operation.wireId}' does not admit ${OneSaySpecMetadata.registryDigestHeader}.",
        );
      }
      final String validOverride = _validateRegistryDigest(registryDigest);
      final OneSayContractProtocol? matchedOverride =
          OneSayContractProtocol.fromDigest(validOverride);
      if (matchedOverride != null && !matchedOverride.served) {
        throw OneSayError.invalidInput(
          'Contract protocol v${matchedOverride.version} registry digest is not currently served.',
        );
      }
      headers[OneSaySpecMetadata.registryDigestHeader] = validOverride;
    } else if (spec.admitsRegistryDigest) {
      final OneSayContractProtocol? opProto =
          OneSayContractProtocol.fromVersion(spec.minimumProtocol);
      final bool opProtocolServed =
          spec.minimumProtocol <= OneSaySpecMetadata.sdkContractProtocol ||
              (opProto?.served ?? false);
      if (opProtocolServed) {
        if (spec.auth == OneSayAuthMode.anonymous) {
          if (spec.minimumProtocol > OneSaySpecMetadata.sdkContractProtocol &&
              opProto != null &&
              opProto.served) {
            headers[OneSaySpecMetadata.registryDigestHeader] = opProto.registryDigest;
          }
        } else {
          final String? configured = this.registryDigest;
          if (configured != null) {
            headers[OneSaySpecMetadata.registryDigestHeader] = configured;
          } else if (spec.minimumProtocol > OneSaySpecMetadata.sdkContractProtocol &&
              opProto != null &&
              opProto.served) {
            headers[OneSaySpecMetadata.registryDigestHeader] = opProto.registryDigest;
          }
        }
      }
    }

    if (bodyBytes != null) {
      headers['Content-Type'] = 'application/json';
    }

    // Validate caller-supplied extraHeaders so reserved/security headers cannot be smuggled or overridden.
    for (final MapEntry<String, String> entry in extraHeaders.entries) {
      final String key = entry.key.trim();
      final String lower = key.toLowerCase();
      if (key.isEmpty || _hasControlChars(key) || _hasControlChars(entry.value)) {
        throw OneSayError.invalidInput('Extra HTTP header contains invalid control characters.');
      }
      if (lower == 'authorization') {
        if (OneSayCredentialGuard.isForbiddenServerApiKey(entry.value)) {
          throw OneSayError.forbiddenServerCredential();
        }
        throw OneSayError.invalidInput(
          "Reserved header '$key' cannot be overridden or injected via extraHeaders; configure OneSayAuthConfig instead.",
        );
      }
      if (_reservedExtraHeaders.contains(lower)) {
        throw OneSayError.invalidInput(
          "Reserved canonical header '$key' cannot be overridden via extraHeaders.",
        );
      }
      headers[key] = entry.value;
    }

    final OneSayHttpRequest httpRequest = OneSayHttpRequest(
      method: spec.method,
      url: resolvedUrl,
      headers: headers,
      body: bodyBytes,
      timeout: effectiveTimeout,
      maxResponseBytes: effectiveMaxBytes,
      cancelToken: cancelToken,
    );

    final OneSayHttpResponse response = await transport.send(httpRequest);
    if (response.body.length > effectiveMaxBytes) {
      throw OneSayError.responseTooLarge(
        limitBytes: effectiveMaxBytes,
        httpStatus: response.statusCode,
        requestId: response.requestId,
      );
    }

    final bool isSuccess = acceptedStatusCodes != null
        ? acceptedStatusCodes.contains(response.statusCode)
        : (response.statusCode >= 200 && response.statusCode <= 299);
    if (!isSuccess) {
      throw OneSayError.decode(
        bodyBytes: response.body,
        httpStatus: response.statusCode,
        headerRequestId: response.requestId,
        retryAfterMs: response.retryAfterMs,
      );
    }

    return response;
  }

  // ---------------------------------------------------------------------------
  // Strongly-typed RTC operations (64 KiB wire bound)
  // ---------------------------------------------------------------------------

  /// `POST /v1/rtc/connections` — returns either immediate 200/201 admission or 202 preparation.
  Future<OneSayResponse<OneSayRtcConnectionCreateResult>> createRtcConnection(
    RTCConnectionCreateRequest request, {
    String? idempotencyKey,
    String? delegationId,
    String? registryDigest,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final Uint8List encodedBody = _encodeJsonBody(request.toJson());
    final OneSayHttpResponse raw = await executeRaw(
      operation: OneSayOperationId.createRTCConnection,
      bodyBytes: encodedBody,
      idempotencyKey: idempotencyKey,
      delegationId: delegationId,
      registryDigest: registryDigest,
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      acceptedStatusCodes: const <int>{200, 201, 202},
      cancelToken: cancelToken,
    );
    if (raw.statusCode == 202) {
      final RTCRoomPreparationAcceptedResponse prep =
          _decodeJsonResponse(raw, RTCRoomPreparationAcceptedResponse.fromJson);
      return OneSayResponse<OneSayRtcConnectionCreateResult>(
        value: OneSayRtcConnectionPreparing(prep.data),
        statusCode: raw.statusCode,
        requestId: raw.requestId,
        headers: raw.headers,
      );
    }
    final RTCConnectionCreateResponse admitted =
        _decodeJsonResponse(raw, RTCConnectionCreateResponse.fromJson);
    return OneSayResponse<OneSayRtcConnectionCreateResult>(
      value: OneSayRtcConnectionAdmitted(admitted.data),
      statusCode: raw.statusCode,
      requestId: raw.requestId,
      headers: raw.headers,
    );
  }

  /// `GET /v1/rtc/connections/{connection_id}`
  Future<OneSayResponse<RTCConnectionResource>> getRtcConnection(
    String connectionId, {
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final OneSayResponse<RTCConnectionResponse> response = await executeJson<RTCConnectionResponse>(
      operation: OneSayOperationId.getRTCConnection,
      pathParams: <String, String>{'connection_id': connectionId},
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      cancelToken: cancelToken,
      fromJson: RTCConnectionResponse.fromJson,
    );
    if (response.value.data.connectionId != connectionId) {
      throw OneSayError.responseInvalid(
        'RTC connection response targeted a different connection identifier.',
        httpStatus: response.statusCode,
        requestId: response.requestId,
        type: 'sdk.rtc_connection_mismatch',
      );
    }
    return OneSayResponse<RTCConnectionResource>(
      value: response.value.data,
      statusCode: response.statusCode,
      requestId: response.requestId,
      headers: response.headers,
    );
  }

  /// `POST /v1/rtc/connections/{connection_id}/revoke`
  Future<OneSayResponse<RTCConnectionResource>> revokeRtcConnection(
    String connectionId, {
    String? idempotencyKey,
    String? delegationId,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final OneSayResponse<RTCConnectionResponse> response = await executeJson<RTCConnectionResponse>(
      operation: OneSayOperationId.revokeRTCConnection,
      pathParams: <String, String>{'connection_id': connectionId},
      body: const <String, Object?>{},
      idempotencyKey: idempotencyKey,
      delegationId: delegationId,
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      cancelToken: cancelToken,
      fromJson: RTCConnectionResponse.fromJson,
    );
    if (response.value.data.connectionId != connectionId) {
      throw OneSayError.responseInvalid(
        'RTC revoke response targeted a different connection identifier.',
        httpStatus: response.statusCode,
        requestId: response.requestId,
        type: 'sdk.rtc_connection_mismatch',
      );
    }
    return OneSayResponse<RTCConnectionResource>(
      value: response.value.data,
      statusCode: response.statusCode,
      requestId: response.requestId,
      headers: response.headers,
    );
  }

  /// `GET /v1/rtc/connections/{connection_id}/media-keys`
  Future<OneSayResponse<RTCMediaKeysResource>> getRtcMediaKeys(
    String connectionId, {
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final OneSayResponse<RTCMediaKeysResponse> response = await executeJson<RTCMediaKeysResponse>(
      operation: OneSayOperationId.getRTCMediaKeys,
      pathParams: <String, String>{'connection_id': connectionId},
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      cancelToken: cancelToken,
      fromJson: RTCMediaKeysResponse.fromJson,
    );
    return OneSayResponse<RTCMediaKeysResource>(
      value: response.value.data,
      statusCode: response.statusCode,
      requestId: response.requestId,
      headers: response.headers,
    );
  }

  /// `POST /v1/devices/{device_id}/agent-calls` (Device principal; NEVER sends `OneSay-Registry-Digest`).
  /// Supports both HTTP 200/201 active call admission and HTTP 202 room preparation responses.
  Future<OneSayResponse<OneSayDeviceAgentCallStartResult>> startDeviceAgentCall({
    required String deviceId,
    required DeviceAgentCallStartRequest request,
    String? idempotencyKey,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final Uint8List encodedBody = _encodeJsonBody(request.toJson());
    final OneSayHttpResponse raw = await executeRaw(
      operation: OneSayOperationId.startDeviceAgentCall,
      pathParams: <String, String>{'device_id': deviceId},
      bodyBytes: encodedBody,
      idempotencyKey: idempotencyKey,
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      acceptedStatusCodes: const <int>{200, 201, 202},
      cancelToken: cancelToken,
    );
    if (raw.statusCode == 202) {
      final RTCRoomPreparationAcceptedResponse prep =
          _decodeJsonResponse(raw, RTCRoomPreparationAcceptedResponse.fromJson);
      return OneSayResponse<OneSayDeviceAgentCallStartResult>(
        value: OneSayDeviceAgentCallPreparing(prep.data),
        statusCode: raw.statusCode,
        requestId: raw.requestId,
        headers: raw.headers,
      );
    }
    final DeviceAgentCallResponse started =
        _decodeJsonResponse(raw, DeviceAgentCallResponse.fromJson);
    return OneSayResponse<OneSayDeviceAgentCallStartResult>(
      value: OneSayDeviceAgentCallStarted(started.data),
      statusCode: raw.statusCode,
      requestId: raw.requestId,
      headers: raw.headers,
    );
  }

  /// `GET /v1/devices/{device_id}/agent-calls` (Device principal; NEVER sends `OneSay-Registry-Digest`).
  Future<OneSayResponse<List<DeviceAgentCallState>>> getDeviceAgentCall(
    String deviceId, {
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final OneSayResponse<DeviceAgentCallListResponse> response =
        await executeJson<DeviceAgentCallListResponse>(
      operation: OneSayOperationId.getDeviceAgentCall,
      pathParams: <String, String>{'device_id': deviceId},
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      cancelToken: cancelToken,
      fromJson: DeviceAgentCallListResponse.fromJson,
    );
    return OneSayResponse<List<DeviceAgentCallState>>(
      value: response.value.data,
      statusCode: response.statusCode,
      requestId: response.requestId,
      headers: response.headers,
    );
  }

  // ---------------------------------------------------------------------------
  // Strongly-typed Guest Agent Call & Visitor Consent operations (anonymous)
  // ---------------------------------------------------------------------------

  /// `POST /v1/agent-calls/join` (anonymous; zero `Authorization` header).
  Future<OneSayResponse<AgentCallJoinResource>> joinAgentCall(
    AgentCallJoinRequest request, {
    String? idempotencyKey,
    String? protocolDigest,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    String? effectiveDigest;
    if (request.visitorContentConsent != null) {
      effectiveDigest = _resolveVisitorConsentProtocolDigest(protocolDigest);
    } else if (protocolDigest != null) {
      effectiveDigest = _validateRegistryDigest(protocolDigest);
    }

    final OneSayResponse<AgentCallJoinResponse> response =
        await executeJson<AgentCallJoinResponse>(
      operation: OneSayOperationId.joinAgentCall,
      body: request.toJson(),
      idempotencyKey: idempotencyKey,
      registryDigest: effectiveDigest,
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      cancelToken: cancelToken,
      fromJson: AgentCallJoinResponse.fromJson,
    );
    return OneSayResponse<AgentCallJoinResource>(
      value: response.value.data,
      statusCode: response.statusCode,
      requestId: response.requestId,
      headers: response.headers,
    );
  }

  /// `POST /v1/agent-calls/visitor-consent/grant` (anonymous; zero `Authorization` header).
  Future<OneSayResponse<VisitorContentConsentResource>> grantVisitorContentConsent(
    VisitorConsentRequest request, {
    String? idempotencyKey,
    String? protocolDigest,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final String effectiveDigest = _resolveVisitorConsentProtocolDigest(protocolDigest);
    final OneSayResponse<VisitorConsentResponse> response =
        await executeJson<VisitorConsentResponse>(
      operation: OneSayOperationId.grantVisitorContentConsent,
      body: request.toJson(),
      idempotencyKey: idempotencyKey,
      registryDigest: effectiveDigest,
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      cancelToken: cancelToken,
      fromJson: VisitorConsentResponse.fromJson,
    );
    return OneSayResponse<VisitorContentConsentResource>(
      value: response.value.data,
      statusCode: response.statusCode,
      requestId: response.requestId,
      headers: response.headers,
    );
  }

  /// `POST /v1/agent-calls/visitor-consent/withdraw` (anonymous; zero `Authorization` header and zero `notice_version`).
  Future<OneSayResponse<VisitorContentConsentResource>> withdrawVisitorContentConsent(
    VisitorConsentWithdrawRequest request, {
    String? idempotencyKey,
    String? protocolDigest,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final String effectiveDigest = _resolveVisitorConsentProtocolDigest(protocolDigest);
    final OneSayResponse<VisitorConsentResponse> response =
        await executeJson<VisitorConsentResponse>(
      operation: OneSayOperationId.withdrawVisitorContentConsent,
      body: request.toJson(),
      idempotencyKey: idempotencyKey,
      registryDigest: effectiveDigest,
      maxResponseBytes: _minInt(defaultMaxResponseBytes, OneSayResponseLimits.rtcAndGuestMaxBytes),
      timeout: timeout,
      cancelToken: cancelToken,
      fromJson: VisitorConsentResponse.fromJson,
    );
    return OneSayResponse<VisitorContentConsentResource>(
      value: response.value.data,
      statusCode: response.statusCode,
      requestId: response.requestId,
      headers: response.headers,
    );
  }

  // ---------------------------------------------------------------------------
  // Strongly-typed RFC 8628 Hardware Companion Pairing operations
  // ---------------------------------------------------------------------------

  /// Parses and validates a hardware companion QR pairing URL.
  ParsedPairingQrCode parsePairingQrUrl(String rawUrl, {Set<String>? allowedHosts}) =>
      OneSayHardwarePairing.parsePairingQrUrl(rawUrl, allowedHosts: allowedHosts);

  /// Normalizes a 6-character Crockford Base32 hardware pairing code.
  String normalizePairingUserCode(String rawCode) =>
      OneSayHardwarePairing.normalizePairingUserCode(rawCode);

  /// `GET /v1/device-pairings/lookup?user_code=...` (verifies zero secret fields in wire payload).
  Future<OneSayResponse<DevicePairingLookupResource>> lookupDevicePairing(
    String userCode, {
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final String normalized = OneSayHardwarePairing.normalizePairingUserCode(userCode);
    final OneSayHttpResponse raw = await executeRaw(
      operation: OneSayOperationId.lookupDevicePairingSession,
      query: <String, String>{'user_code': normalized},
      timeout: timeout,
      cancelToken: cancelToken,
    );
    OneSayHardwarePairing.assertNoForbiddenSecretFieldsInBytes(raw.body);
    final DevicePairingLookupResponse envelope =
        _decodeJsonResponse(raw, DevicePairingLookupResponse.fromJson);
    return OneSayResponse<DevicePairingLookupResource>(
      value: envelope.data,
      statusCode: raw.statusCode,
      requestId: raw.requestId,
      headers: raw.headers,
    );
  }

  /// `POST /v1/device-pairings/claim` (normalizes `user_code` and verifies zero secret fields in wire payload).
  Future<OneSayResponse<DevicePairingClaimResource>> claimDevicePairing(
    DevicePairingConfirmRequest request, {
    String? idempotencyKey,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final String normalizedCode =
        OneSayHardwarePairing.normalizePairingUserCode(request.userCode);
    final DevicePairingConfirmRequest normalizedRequest = DevicePairingConfirmRequest(
      userCode: normalizedCode,
      workspaceMode: request.workspaceMode,
      projectId: request.projectId,
      environmentId: request.environmentId,
      deviceName: request.deviceName,
      transferConfirmed: request.transferConfirmed,
      copyConfiguration: request.copyConfiguration,
    );
    final Uint8List encodedBody = _encodeJsonBody(normalizedRequest.toJson());
    final OneSayHttpResponse raw = await executeRaw(
      operation: OneSayOperationId.claimDevicePairingSession,
      bodyBytes: encodedBody,
      idempotencyKey: idempotencyKey,
      timeout: timeout,
      cancelToken: cancelToken,
    );
    OneSayHardwarePairing.assertNoForbiddenSecretFieldsInBytes(raw.body);
    final DevicePairingConfirmResponse envelope =
        _decodeJsonResponse(raw, DevicePairingConfirmResponse.fromJson);
    return OneSayResponse<DevicePairingClaimResource>(
      value: envelope.data,
      statusCode: raw.statusCode,
      requestId: raw.requestId,
      headers: raw.headers,
    );
  }

  /// `GET /v1/me/devices` (verifies zero secret fields in wire payload).
  Future<OneSayResponse<List<MyDeviceSummary>>> listMyDevices({
    bool includeRevoked = false,
    Duration? timeout,
    OneSayCancelToken? cancelToken,
  }) async {
    final Map<String, String> query =
        includeRevoked ? const <String, String>{'include_revoked': 'true'} : const <String, String>{};
    final OneSayHttpResponse raw = await executeRaw(
      operation: OneSayOperationId.listMyDevices,
      query: query,
      timeout: timeout,
      cancelToken: cancelToken,
    );
    OneSayHardwarePairing.assertNoForbiddenSecretFieldsInBytes(raw.body);
    final MyDeviceListResponse envelope =
        _decodeJsonResponse(raw, MyDeviceListResponse.fromJson);
    return OneSayResponse<List<MyDeviceSummary>>(
      value: envelope.data,
      statusCode: raw.statusCode,
      requestId: raw.requestId,
      headers: raw.headers,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  bool _isDevicePrincipalExecution(OneSayOperationSpec spec) {
    if (spec.isDevicePrincipal) return true;
    if (spec.auth == OneSayAuthMode.deviceSecret ||
        spec.auth == OneSayAuthMode.provisioningCode) {
      return true;
    }
    return auth is OneSayDeviceStaticBearerAuth || auth is OneSayDeviceBearerTokenProviderAuth;
  }

  Future<String> _resolveBearerToken(OneSayOperationId operation) async {
    final OneSayAuthConfig currentAuth = auth;
    switch (currentAuth) {
      case OneSayAnonymousAuth():
        throw OneSayError.authenticationRequired(
          "Operation '${operation.wireId}' requires a short-lived bearer token; client was initialized in anonymous mode.",
        );
      case OneSayStaticBearerAuth(:final String token):
        return OneSayCredentialGuard.validateClientBearerToken(token);
      case OneSayDeviceStaticBearerAuth(:final String token):
        return OneSayCredentialGuard.validateClientBearerToken(token);
      case OneSayBearerTokenProviderAuth(:final OneSayTokenProvider tokenProvider):
        final String raw = await tokenProvider();
        return OneSayCredentialGuard.validateClientBearerToken(raw);
      case OneSayDeviceBearerTokenProviderAuth(:final OneSayTokenProvider tokenProvider):
        final String raw = await tokenProvider();
        return OneSayCredentialGuard.validateClientBearerToken(raw);
    }
  }

  String _resolveVisitorConsentProtocolDigest(String? explicitDigest) {
    if (explicitDigest != null) {
      final String valid = _validateRegistryDigest(explicitDigest);
      if (_legacyConsentProtocolDigests.contains(valid)) {
        throw OneSayError.invalidInput(
          'Visitor content consent requires contract protocol 6 or newer.',
        );
      }
      return valid;
    }
    return OneSayContractProtocol.v6.registryDigest;
  }

  Uri _buildUrl({
    required OneSayOperationSpec spec,
    required Map<String, String> pathParams,
    required Map<String, String> query,
  }) {
    String resolvedPath = spec.path;
    for (final String name in spec.pathParams) {
      final String? rawValue = pathParams[name];
      if (rawValue == null || rawValue.isEmpty) {
        throw OneSayError.invalidInput(
          "Missing required path parameter '$name' for ${spec.operationId.wireId}.",
        );
      }
      resolvedPath = resolvedPath.replaceAll('{$name}', Uri.encodeComponent(rawValue));
    }
    if (resolvedPath.contains('{')) {
      throw OneSayError.invalidInput(
        "Unresolved path template parameter in '$resolvedPath'.",
      );
    }

    final Uri base = Uri.parse(environment.resolveUrl(resolvedPath));
    if (query.isEmpty) {
      return base;
    }
    final List<String> sortedKeys = query.keys.toList()..sort();
    final String encodedQuery = sortedKeys
        .map((String k) => '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(query[k]!)}')
        .join('&');
    return base.replace(query: encodedQuery);
  }

  Uint8List _encodeJsonBody(Map<String, Object?> body) {
    try {
      return Uint8List.fromList(utf8.encode(jsonEncode(body)));
    } on Object catch (error) {
      throw OneSayError.invalidInput('Unable to encode request body as JSON: $error');
    }
  }

  T _decodeJsonResponse<T>(
    OneSayHttpResponse response,
    T Function(Map<String, Object?> json) fromJson,
  ) {
    if (response.body.isEmpty) {
      throw OneSayError.responseInvalid(
        'OneSay API response body is empty.',
        httpStatus: response.statusCode,
        requestId: response.requestId,
      );
    }
    try {
      final Object? decoded = jsonDecode(utf8.decode(response.body));
      if (decoded is! Map<String, Object?>) {
        throw OneSayError.responseInvalid(
          'OneSay API response root must be a JSON object.',
          httpStatus: response.statusCode,
          requestId: response.requestId,
        );
      }
      return fromJson(decoded);
    } on OneSayError {
      rethrow;
    } on Object catch (error) {
      throw OneSayError.responseInvalid(
        'OneSay API response failed schema decoding: $error',
        httpStatus: response.statusCode,
        requestId: response.requestId,
      );
    }
  }

  static void _validateEnvironmentBaseUrl(String rawBaseUrl) {
    final Uri? parsed = Uri.tryParse(rawBaseUrl);
    if (parsed == null || !parsed.hasScheme || !parsed.hasAuthority || parsed.host.isEmpty) {
      throw OneSayError.invalidInput('OneSay environment base URL is invalid.');
    }
    if (parsed.userInfo.isNotEmpty ||
        parsed.authority.contains('@') ||
        parsed.hasQuery ||
        parsed.hasFragment) {
      throw OneSayError.invalidInput(
        'OneSay environment base URL must not contain credentials, query parameters, or fragments.',
      );
    }
    final String scheme = parsed.scheme.toLowerCase();
    final String host = parsed.host.toLowerCase();
    String hostNoDots = host;
    while (hostNoDots.endsWith('.')) {
      hostNoDots = hostNoDots.substring(0, hostNoDots.length - 1);
    }
    if (hostNoDots == _legacyForbiddenDomain ||
        hostNoDots.endsWith('.$_legacyForbiddenDomain')) {
      throw OneSayError.invalidInput(
        'OneSay environment base URL must not target a retired legacy domain.',
      );
    }
    final bool isLoopback =
        host == 'localhost' || host == '127.0.0.1' || host == '::1' || host == '[::1]';
    if (!(scheme == 'https' || (scheme == 'http' && isLoopback))) {
      throw OneSayError.invalidInput(
        'OneSay environment base URL must use HTTPS (or loopback HTTP for local development).',
      );
    }
  }

  static String _validateRegistryDigest(String raw) {
    if (raw.length != 64) {
      throw OneSayError.invalidInput(
        '${OneSaySpecMetadata.registryDigestHeader} must be a 64-character lowercase hex SHA-256 digest.',
      );
    }
    for (int i = 0; i < raw.length; i++) {
      final int c = raw.codeUnitAt(i);
      final bool isDigit = c >= 0x30 && c <= 0x39;
      final bool isLowerHex = c >= 0x61 && c <= 0x66;
      if (!(isDigit || isLowerHex)) {
        throw OneSayError.invalidInput(
          '${OneSaySpecMetadata.registryDigestHeader} must be a 64-character lowercase hex SHA-256 digest.',
        );
      }
    }
    return raw;
  }

  static String? _resolveProtocolDigest({
    required OneSayContractProtocol? contractProtocol,
    required String? registryDigest,
  }) {
    if (contractProtocol != null && !contractProtocol.served) {
      throw OneSayError.invalidInput(
        'Contract protocol v${contractProtocol.version} is not currently served; choose a served protocol.',
      );
    }
    if (registryDigest != null) {
      final String valid = _validateRegistryDigest(registryDigest);
      final OneSayContractProtocol? matched = OneSayContractProtocol.fromDigest(valid);
      if (matched != null && !matched.served) {
        throw OneSayError.invalidInput(
          'Contract protocol v${matched.version} registry digest is not currently served.',
        );
      }
      if (contractProtocol != null && contractProtocol.registryDigest != valid) {
        throw OneSayError.invalidInput(
          'Configured contractProtocol and registryDigest refer to different contract protocols.',
        );
      }
      return valid;
    }
    return contractProtocol?.registryDigest;
  }

  static bool _hasControlChars(String value) {
    for (int i = 0; i < value.length; i++) {
      final int code = value.codeUnitAt(i);
      if (code < 0x20 || code == 0x7F) return true;
    }
    return false;
  }

  static int _minInt(int a, int b) => a < b ? a : b;
}
