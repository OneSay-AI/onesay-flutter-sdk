import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../control/generated/generated_models.dart';
import '../control/generated/generated_spec.dart';
import '../control/onesay_control_client.dart';
import '../control/onesay_error.dart';
import '../control/onesay_http_transport.dart';
import '../control/onesay_idempotency.dart';
import '../crypto/onesay_crypto.dart';
import 'onesay_consent_state_machine.dart';

/// Platform-independent RTC token response mapped directly to upstream `livekit_client`
/// `TokenSourceResponse` and `Room.connect(serverUrl, participantToken)`.
final class OneSayTokenResponse {
  const OneSayTokenResponse({
    required this.serverUrl,
    required this.participantToken,
    this.participantName,
    this.roomName,
  });

  final String serverUrl;
  final String participantToken;
  final String? participantName;
  final String? roomName;

  Uri? get serverUri => Uri.tryParse(serverUrl);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OneSayTokenResponse &&
          other.serverUrl == serverUrl &&
          other.participantToken == participantToken &&
          other.participantName == participantName &&
          other.roomName == roomName);

  @override
  int get hashCode => Object.hash(serverUrl, participantToken, participantName, roomName);
}

/// Non-secret metadata captured from the latest successful pre-join admission.
/// Intentionally omits raw bearer credentials, access tokens, and rejoin secrets.
final class OneSayAdmissionSnapshot {
  const OneSayAdmissionSnapshot({
    required this.roomId,
    required this.connectionId,
    required this.participantId,
    this.agentCallLinkId,
    this.connectionGeneration,
    this.consent,
    this.capabilities,
    this.microphonePublicationId,
  });

  final String? roomId;
  final String? connectionId;
  final String? participantId;
  final String? agentCallLinkId;
  final int? connectionGeneration;
  final OneSayVisitorConsentSnapshot? consent;
  final RTCConnectionCapabilities? capabilities;
  final String? microphonePublicationId;

  OneSayAdmissionSnapshot copyWithConsent(OneSayVisitorConsentSnapshot? nextConsent) {
    return OneSayAdmissionSnapshot(
      roomId: roomId,
      connectionId: connectionId,
      participantId: participantId,
      agentCallLinkId: agentCallLinkId,
      connectionGeneration: connectionGeneration,
      consent: nextConsent,
      capabilities: capabilities,
      microphonePublicationId: microphonePublicationId,
    );
  }
}

/// Post-disconnect diagnostic snapshot surfaced by [fetchCallEndReason] AFTER stock `Room` disconnects.
final class OneSayCallEndReason {
  const OneSayCallEndReason({
    required this.roomId,
    required this.state,
    this.connectionId,
    this.endReason,
    this.revokedAt,
  });

  final String? roomId;
  final String state;
  final String? connectionId;
  final String? endReason;
  final String? revokedAt;
}

/// Supported pre-join admission modes for [OneSayTokenSourceCore].
sealed class OneSayTokenSourceMode {
  const OneSayTokenSourceMode();
}

/// Mode A: Anonymous shareable Agent Call Link (`POST /v1/agent-calls/join`).
final class OneSayGuestTokenMode extends OneSayTokenSourceMode {
  const OneSayGuestTokenMode({
    this.environment = OneSayEnvironment.production,
    required this.joinSecret,
    required this.displayName,
    this.rejoinSecret,
    this.visitorContentConsent,
    this.protocolDigest,
    this.idempotencyKey,
  });

  final OneSayEnvironment environment;
  final String joinSecret;
  final String displayName;
  final String? rejoinSecret;
  final VisitorContentConsentDecisionInput? visitorContentConsent;
  final String? protocolDigest;
  final String? idempotencyKey;
}

/// Mode B: Authenticated Room admission (`POST /v1/rtc/connections`) with HTTP 202 preparation retry.
final class OneSayAuthenticatedTokenMode extends OneSayTokenSourceMode {
  const OneSayAuthenticatedTokenMode({
    required this.control,
    required this.roomId,
    required this.appSessionId,
    this.delegationId,
    this.mediaEncryption,
    this.microphoneSourceId,
    this.agent,
    this.idempotencyKey,
  });

  final OneSayControlClient control;
  final String roomId;
  final String appSessionId;
  final String? delegationId;
  final String? mediaEncryption;
  final String? microphoneSourceId;
  final RTCConnectionAgentOptions? agent;
  final String? idempotencyKey;
}

/// Mode C: Device-initiated Agent Call (`POST /v1/devices/{deviceId}/agent-calls`; ZERO `OneSay-Registry-Digest`).
final class OneSayDeviceTokenMode extends OneSayTokenSourceMode {
  const OneSayDeviceTokenMode({
    this.environment = OneSayEnvironment.production,
    required this.deviceId,
    this.agentProfile = OneSayTokenSourceCore.defaultDeviceAgentProfile,
    this.sourceId,
    required this.deviceAccessTokenProvider,
    this.idempotencyKey,
  });

  final OneSayEnvironment environment;
  final String deviceId;
  final String agentProfile;
  final String? sourceId;
  final OneSayTokenProvider deviceAccessTokenProvider;
  final String? idempotencyKey;
}

/// Internal secret-free configuration extracted from [OneSayTokenSourceMode] at construction
/// so guest `joinSecret`/`rejoinSecret` strings are never strongly retained after [clearSecrets].
sealed class _TokenSourceConfig {
  const _TokenSourceConfig();
}

final class _GuestTokenConfig extends _TokenSourceConfig {
  const _GuestTokenConfig({
    required this.environment,
    required this.displayName,
    this.visitorContentConsent,
    this.protocolDigest,
    this.idempotencyKey,
  });

  final OneSayEnvironment environment;
  final String displayName;
  final VisitorContentConsentDecisionInput? visitorContentConsent;
  final String? protocolDigest;
  final String? idempotencyKey;
}

final class _AuthenticatedTokenConfig extends _TokenSourceConfig {
  const _AuthenticatedTokenConfig(this.mode);

  final OneSayAuthenticatedTokenMode mode;
}

final class _DeviceTokenConfig extends _TokenSourceConfig {
  const _DeviceTokenConfig(this.mode);

  final OneSayDeviceTokenMode mode;
}

/// Sleep callback for HTTP 202 room-preparation polling (injectable for deterministic tests).
typedef OneSaySleepCallback = Future<void> Function(
  Duration duration,
  OneSayCancelToken cancelToken,
);

/// Platform-independent pre-join token source powering `OneSayTokenSource`.
///
/// Architectural guarantees:
/// - Zero local wall-clock JWT expiry validation (the realtime server validates token expiry authoritatively).
/// - Zero post-join Control mutation calls and zero client-side call-expiry timers.
/// - Rejoin secrets live strictly in memory and are zeroized immediately on [clearSecrets],
///   cancelling every in-flight HTTP admission/retry request and blocking late writeback after every `await`.
final class OneSayTokenSourceCore {
  static const int maxRoomPreparationAttempts = 20;
  static const int maxRoomPreparationRetryDelayMs = 5000;
  /// The default agent profile for Mode C device-initiated calls: `call`, the Environment's realtime Agent, the one
  /// profile OneSay offers. The service refuses any other profile with `resource_not_found`.
  static const String defaultDeviceAgentProfile = 'call';
  static const int _guestSecretLength = 43;

  OneSayTokenSourceCore({
    required OneSayTokenSourceMode mode,
    OneSayHttpTransport? transport,
    OneSayConsentStateMachine? consentStateMachine,
    OneSaySleepCallback? sleep,
    String Function()? idempotencyKeyGenerator,
  })  : _config = _extractConfig(mode),
        _ownsTransport = transport == null && mode is! OneSayAuthenticatedTokenMode,
        _transport = transport ??
            (mode is OneSayAuthenticatedTokenMode
                ? mode.control.transport
                : DartIoOneSayTransport()),
        _consentStateMachine = consentStateMachine,
        _sleep = sleep ?? _defaultCancellableSleep,
        _idempotencyKeyGenerator = idempotencyKeyGenerator ?? OneSayIdempotency.generate {
    if (mode is OneSayGuestTokenMode) {
      _joinSecretBytes = Uint8List.fromList(utf8.encode(mode.joinSecret));
      _rejoinSecretBytes = mode.rejoinSecret == null
          ? Uint8List(0)
          : Uint8List.fromList(utf8.encode(mode.rejoinSecret!));
    } else {
      _joinSecretBytes = Uint8List(0);
      _rejoinSecretBytes = Uint8List(0);
    }
  }

  static _TokenSourceConfig _extractConfig(OneSayTokenSourceMode mode) {
    switch (mode) {
      case OneSayGuestTokenMode():
        return _GuestTokenConfig(
          environment: mode.environment,
          displayName: mode.displayName,
          visitorContentConsent: mode.visitorContentConsent,
          protocolDigest: mode.protocolDigest,
          idempotencyKey: mode.idempotencyKey,
        );
      case OneSayAuthenticatedTokenMode():
        return _AuthenticatedTokenConfig(mode);
      case OneSayDeviceTokenMode():
        return _DeviceTokenConfig(mode);
    }
  }

  final _TokenSourceConfig _config;
  final OneSayHttpTransport _transport;
  final bool _ownsTransport;
  final OneSayConsentStateMachine? _consentStateMachine;
  final OneSaySleepCallback _sleep;
  final String Function() _idempotencyKeyGenerator;

  bool _cleared = false;
  bool _usedInitialKey = false;
  late Uint8List _joinSecretBytes;
  late Uint8List _rejoinSecretBytes;
  final Set<OneSayCancelToken> _activeTokens = <OneSayCancelToken>{};
  OneSayAdmissionSnapshot? _lastAdmission;

  /// Latest non-secret admission metadata from a successful [fetch].
  OneSayAdmissionSnapshot? get lastAdmission => _lastAdmission;

  /// Whether [clearSecrets] has been invoked on this token source.
  bool get isCleared => _cleared;

  /// Whether an in-memory guest `rejoin_secret` is currently cached (never exposes the raw secret).
  bool get hasCachedRejoinSecret => !_cleared && _rejoinSecretBytes.isNotEmpty;

  /// Immediately cancels every in-flight admission HTTP request and preparation sleep,
  /// zeroizes all in-memory secrets (`join_secret`, `rejoin_secret`), and prevents any
  /// racing fetch from storing secrets or returning credentials.
  void clearSecrets() {
    _cleared = true;
    final List<OneSayCancelToken> snapshot = List<OneSayCancelToken>.of(_activeTokens);
    _activeTokens.clear();
    for (final OneSayCancelToken token in snapshot) {
      token.cancel();
    }
    OneSayCrypto.zeroizeBytes(_joinSecretBytes);
    OneSayCrypto.zeroizeBytes(_rejoinSecretBytes);
    _joinSecretBytes = Uint8List(0);
    _rejoinSecretBytes = Uint8List(0);
    _lastAdmission = null;
    if (_ownsTransport) {
      _transport.close(force: true);
    }
  }

  /// Fetches fresh pre-join RTC credentials for stock LiveKit `Room` or `Session`.
  Future<OneSayTokenResponse> fetch({String? participantNameOverride}) async {
    _assertNotCleared();
    final _TokenSourceConfig config = _config;
    switch (config) {
      case _GuestTokenConfig():
        return _fetchGuest(
          config: config,
          displayName: participantNameOverride ?? config.displayName,
        );
      case _AuthenticatedTokenConfig(:final OneSayAuthenticatedTokenMode mode):
        return _fetchAuthenticated(
          mode: mode,
          participantNameOverride: participantNameOverride,
        );
      case _DeviceTokenConfig(:final OneSayDeviceTokenMode mode):
        return _fetchDevice(
          mode: mode,
          participantNameOverride: participantNameOverride,
        );
    }
  }

  /// Grants visitor conversation content delivery consent using this guest token source's
  /// in-memory `join_secret` and cached `rejoin_secret` without exposing secrets to UI state.
  Future<VisitorContentConsentResource> grantVisitorConsent({
    String? noticeVersion,
    String? idempotencyKey,
  }) async {
    _assertNotCleared();
    final _TokenSourceConfig config = _config;
    if (config is! _GuestTokenConfig) {
      throw OneSayError.invalidInput('grantVisitorConsent is only available in guest mode.');
    }
    if (_joinSecretBytes.isEmpty || _rejoinSecretBytes.isEmpty) {
      throw OneSayError(
        code: OneSayErrorCode.resourceStateInvalid,
        rawCode: OneSayErrorCode.resourceStateInvalid.wireCode,
        message: 'Guest seat secrets are unavailable; join the call before mutating visitor consent.',
        type: 'sdk.guest_secrets_unavailable',
        isRetryable: false,
      );
    }
    final String joinSecret = utf8.decode(_joinSecretBytes);
    final String rejoinSecret = utf8.decode(_rejoinSecretBytes);
    final OneSayControlClient client = OneSayControlClient.anonymous(
      environment: config.environment,
      transport: _transport,
    );
    final String key = _resolveRequestKey(explicit: idempotencyKey);
    final VisitorConsentRequest req = VisitorConsentRequest(
      joinSecret: joinSecret,
      rejoinSecret: rejoinSecret,
      noticeVersion: noticeVersion,
    );
    final OneSayResponse<VisitorContentConsentResource> response = await _runTracked(
      (OneSayCancelToken cancelToken) => client.grantVisitorContentConsent(
        req,
        idempotencyKey: key,
        protocolDigest: config.protocolDigest,
        cancelToken: cancelToken,
      ),
    );
    _assertNotCleared();
    _updateAdmissionConsent(response.value);
    return response.value;
  }

  /// Immediately withdraws visitor conversation content delivery consent using this guest
  /// token source's in-memory `join_secret` and cached `rejoin_secret` (zero `notice_version`).
  Future<VisitorContentConsentResource> withdrawVisitorConsent({
    String? idempotencyKey,
  }) async {
    _assertNotCleared();
    final _TokenSourceConfig config = _config;
    if (config is! _GuestTokenConfig) {
      throw OneSayError.invalidInput('withdrawVisitorConsent is only available in guest mode.');
    }
    if (_joinSecretBytes.isEmpty || _rejoinSecretBytes.isEmpty) {
      throw OneSayError(
        code: OneSayErrorCode.resourceStateInvalid,
        rawCode: OneSayErrorCode.resourceStateInvalid.wireCode,
        message: 'Guest seat secrets are unavailable; join the call before withdrawing visitor consent.',
        type: 'sdk.guest_secrets_unavailable',
        isRetryable: false,
      );
    }
    final String joinSecret = utf8.decode(_joinSecretBytes);
    final String rejoinSecret = utf8.decode(_rejoinSecretBytes);
    final OneSayControlClient client = OneSayControlClient.anonymous(
      environment: config.environment,
      transport: _transport,
    );
    final String key = _resolveRequestKey(explicit: idempotencyKey);
    final VisitorConsentWithdrawRequest req = VisitorConsentWithdrawRequest(
      joinSecret: joinSecret,
      rejoinSecret: rejoinSecret,
    );
    final OneSayResponse<VisitorContentConsentResource> response = await _runTracked(
      (OneSayCancelToken cancelToken) => client.withdrawVisitorContentConsent(
        req,
        idempotencyKey: key,
        protocolDigest: config.protocolDigest,
        cancelToken: cancelToken,
      ),
    );
    _assertNotCleared();
    _updateAdmissionConsent(response.value);
    return response.value;
  }

  /// Post-disconnect diagnostic helper invoked AFTER stock LiveKit `Room` disconnects
  /// to retrieve the business end reason (`budget_exceeded`, `consent_revoked`,
  /// `delegation_revoked`, or revocation metadata). Never call during an active call.
  Future<OneSayCallEndReason?> fetchCallEndReason({
    String? roomId,
    String? connectionId,
  }) async {
    final _TokenSourceConfig config = _config;
    switch (config) {
      case _DeviceTokenConfig(:final OneSayDeviceTokenMode mode):
        final OneSayControlClient client = OneSayControlClient.forDevice(
          environment: mode.environment,
          deviceAccessTokenProvider: mode.deviceAccessTokenProvider,
          transport: _transport,
        );
        final String? targetRoomId = roomId ?? _lastAdmission?.roomId;
        final OneSayResponse<List<DeviceAgentCallState>> response =
            await client.getDeviceAgentCall(mode.deviceId);
        DeviceAgentCallState? matched;
        if (targetRoomId != null) {
          for (final DeviceAgentCallState item in response.value) {
            if (item.roomId == targetRoomId) {
              matched = item;
              break;
            }
          }
        }
        matched ??= response.value.isNotEmpty ? response.value.first : null;
        if (matched == null) return null;
        return OneSayCallEndReason(
          roomId: matched.roomId,
          connectionId: connectionId ?? _lastAdmission?.connectionId,
          state: matched.state,
          endReason: matched.endReason,
        );

      case _AuthenticatedTokenConfig(:final OneSayAuthenticatedTokenMode mode):
        final String? targetConnectionId = connectionId ?? _lastAdmission?.connectionId;
        if (targetConnectionId == null || targetConnectionId.isEmpty) {
          return null;
        }
        final OneSayResponse<RTCConnectionResource> response =
            await mode.control.getRtcConnection(targetConnectionId);
        final RTCConnectionResource res = response.value;
        return OneSayCallEndReason(
          roomId: res.roomId,
          connectionId: res.connectionId,
          state: res.state,
          endReason: res.revokedAt != null ? 'revoked' : null,
          revokedAt: res.revokedAt,
        );

      case _GuestTokenConfig():
        // Anonymous guest links have no post-disconnect Control read endpoint.
        return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Mode A: Guest Agent Call Link
  // ---------------------------------------------------------------------------

  Future<OneSayTokenResponse> _fetchGuest({
    required _GuestTokenConfig config,
    required String displayName,
  }) async {
    _assertNotCleared();
    _validateDisplayName(displayName);

    final String joinSecret = utf8.decode(_joinSecretBytes);
    if (!_isValidGuestSecret(joinSecret)) {
      throw OneSayError.invalidInput(
        'joinSecret must be a $_guestSecretLength-character URL-safe token ([A-Za-z0-9_-]).',
      );
    }

    String? currentRejoinSecret;
    if (_rejoinSecretBytes.isNotEmpty) {
      final String rawRejoin = utf8.decode(_rejoinSecretBytes);
      if (!_isValidGuestSecret(rawRejoin)) {
        throw OneSayError.invalidInput(
          'rejoinSecret must be a $_guestSecretLength-character URL-safe token ([A-Za-z0-9_-]).',
        );
      }
      currentRejoinSecret = rawRejoin;
    }

    // Only omit initial visitor_content_consent once a rejoin_secret is present so
    // retrying after a transient first-join failure still submits initial consent.
    final bool isReconnect = currentRejoinSecret != null;
    final String requestKey = _nextIdempotencyKey(
      initialKey: config.idempotencyKey,
      isDelegated: false,
    );
    final AgentCallJoinRequest joinRequest = AgentCallJoinRequest(
      joinSecret: joinSecret,
      displayName: displayName,
      rejoinSecret: currentRejoinSecret,
      visitorContentConsent: isReconnect ? null : config.visitorContentConsent,
    );

    final OneSayControlClient client = OneSayControlClient.anonymous(
      environment: config.environment,
      transport: _transport,
    );

    final OneSayResponse<AgentCallJoinResource> response = await _runTracked(
      (OneSayCancelToken cancelToken) => client.joinAgentCall(
        joinRequest,
        idempotencyKey: requestKey,
        protocolDigest: config.protocolDigest,
        cancelToken: cancelToken,
      ),
    );

    // Re-check cleared immediately after awaiting network I/O BEFORE writing back any secret.
    _assertNotCleared();

    final AgentCallJoinResource resource = response.value;
    if (resource.roomId.isEmpty) {
      throw OneSayError.responseInvalid(
        'Guest admission response is missing room_id.',
        httpStatus: response.statusCode,
        requestId: response.requestId,
      );
    }
    if (!_isAdmittedConnectionState(resource.state) || resource.revokedAt != null) {
      throw OneSayError.responseInvalid(
        "Guest admission returned non-connectable connection state '${resource.state}'.",
        httpStatus: response.statusCode,
        requestId: response.requestId,
      );
    }

    final (String serverUrl, String participantToken) = _validateConnectionMaterial(
      resource.connectionMaterial,
      httpStatus: response.statusCode,
      requestId: response.requestId,
    );

    final String? nextRejoin = resource.rejoinSecret;
    if (nextRejoin != null) {
      if (!_isValidGuestSecret(nextRejoin)) {
        throw OneSayError.responseInvalid(
          'Guest admission returned a malformed rejoin_secret.',
          httpStatus: response.statusCode,
          requestId: response.requestId,
        );
      }
      _assertNotCleared();
      OneSayCrypto.zeroizeBytes(_rejoinSecretBytes);
      _rejoinSecretBytes = Uint8List.fromList(utf8.encode(nextRejoin));
    }

    final OneSayVisitorConsentSnapshot? consentSnapshot =
        OneSayVisitorConsentSnapshot.parse(
              state: resource.contentConsentState,
              epoch: resource.contentConsentEpoch,
            ) ??
            OneSayVisitorConsentSnapshot.parseFromJwtClaims(participantToken);

    _assertNotCleared();
    _lastAdmission = OneSayAdmissionSnapshot(
      roomId: resource.roomId,
      connectionId: resource.connectionId,
      participantId: resource.participantId,
      agentCallLinkId: resource.agentCallLinkId,
      connectionGeneration: resource.connectionGeneration,
      consent: consentSnapshot,
      capabilities: resource.capabilities,
      microphonePublicationId: resource.microphonePublication.publicationId,
    );
    if (consentSnapshot != null) {
      _consentStateMachine?.apply(consentSnapshot);
    }

    return OneSayTokenResponse(
      serverUrl: serverUrl,
      participantToken: participantToken,
      participantName: displayName,
      roomName: resource.roomId,
    );
  }

  // ---------------------------------------------------------------------------
  // Mode B: Authenticated Room Admission (with HTTP 202 room preparation retry)
  // ---------------------------------------------------------------------------

  Future<OneSayTokenResponse> _fetchAuthenticated({
    required OneSayAuthenticatedTokenMode mode,
    required String? participantNameOverride,
  }) async {
    _assertNotCleared();
    if (mode.roomId.isEmpty || mode.appSessionId.isEmpty) {
      throw OneSayError.invalidInput('roomId and appSessionId must not be empty.');
    }

    final bool isDelegated = mode.delegationId != null;
    if (isDelegated && mode.idempotencyKey == null) {
      throw OneSayError.invalidInput(
        'Delegated RTC connections require an explicit Consent-bound idempotencyKey.',
      );
    }

    final String baseKey = _nextIdempotencyKey(
      initialKey: mode.idempotencyKey,
      isDelegated: isDelegated,
    );
    final RTCConnectionCreateRequest payload = RTCConnectionCreateRequest(
      roomId: mode.roomId,
      appSessionId: mode.appSessionId,
      mediaEncryption: mode.mediaEncryption,
      microphoneSourceId: mode.microphoneSourceId,
      agent: mode.agent,
    );

    String currentAttemptKey = baseKey;
    for (int attempt = 0; attempt <= maxRoomPreparationAttempts; attempt++) {
      _assertNotCleared();
      final String requestAttemptKey = currentAttemptKey;
      final OneSayResponse<OneSayRtcConnectionCreateResult> response = await _runTracked(
        (OneSayCancelToken cancelToken) => mode.control.createRtcConnection(
          payload,
          idempotencyKey: requestAttemptKey,
          delegationId: mode.delegationId,
          cancelToken: cancelToken,
        ),
      );

      _assertNotCleared();

      final OneSayRtcConnectionCreateResult result = response.value;
      switch (result) {
        case OneSayRtcConnectionAdmitted(:final RTCConnectionAdmissionResource admission):
          if (admission.roomId != mode.roomId) {
            throw OneSayError.responseInvalid(
              'RTC connection admission targeted a different room.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          if (admission.appSessionId != mode.appSessionId) {
            throw OneSayError.responseInvalid(
              'RTC connection admission targeted a different application session.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          if (!_isAdmittedConnectionState(admission.state) || admission.revokedAt != null) {
            throw OneSayError.responseInvalid(
              "RTC connection admission returned non-connectable state '${admission.state}'.",
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          final (String serverUrl, String participantToken) = _validateConnectionMaterial(
            admission.connectionMaterial,
            httpStatus: response.statusCode,
            requestId: response.requestId,
          );
          final OneSayVisitorConsentSnapshot? consentSnapshot =
              OneSayVisitorConsentSnapshot.parseFromJwtClaims(participantToken);
          _assertNotCleared();
          _lastAdmission = OneSayAdmissionSnapshot(
            roomId: admission.roomId,
            connectionId: admission.connectionId,
            participantId: admission.participantId,
            connectionGeneration: admission.connectionGeneration,
            consent: consentSnapshot,
            capabilities: admission.capabilities,
            microphonePublicationId: admission.microphonePublication?.publicationId,
          );
          if (consentSnapshot != null) {
            _consentStateMachine?.apply(consentSnapshot);
          }
          return OneSayTokenResponse(
            serverUrl: serverUrl,
            participantToken: participantToken,
            participantName: participantNameOverride,
            roomName: admission.roomId,
          );

        case OneSayRtcConnectionPreparing(:final RTCRoomPreparationAcceptedResource preparation):
          if (preparation.roomId != mode.roomId) {
            throw OneSayError.responseInvalid(
              'RTC room preparation response targeted a different room.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          if (preparation.state != 'preparing' || preparation.retryAfterMs < 1) {
            throw OneSayError.responseInvalid(
              'RTC room preparation response has invalid state or retry_after_ms.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          final int clampedMs = preparation.retryAfterMs > maxRoomPreparationRetryDelayMs
              ? maxRoomPreparationRetryDelayMs
              : preparation.retryAfterMs;
          if (isDelegated || attempt >= maxRoomPreparationAttempts) {
            throw OneSayError(
              code: OneSayErrorCode.serviceUnavailable,
              rawCode: OneSayErrorCode.serviceUnavailable.wireCode,
              message: isDelegated
                  ? 'Room is preparing; delegated connection requires a fresh Consent-bound retry.'
                  : 'Room preparation did not complete within maximum retry attempts.',
              type: 'sdk.rtc_room_preparing',
              requestId: response.requestId,
              httpStatus: response.statusCode,
              retryAfterMs: clampedMs,
              isRetryable: true,
            );
          }

          // Derive next retry key BEFORE sleeping so 255-byte overflow surfaces immediately.
          final String nextKey;
          try {
            nextKey = OneSayIdempotency.deriveRoomPreparationKey(
              baseKey: baseKey,
              attempt: attempt + 1,
            );
          } on OneSayError {
            throw OneSayError(
              code: OneSayErrorCode.serviceUnavailable,
              rawCode: OneSayErrorCode.serviceUnavailable.wireCode,
              message: 'Room is preparing; retry with a shorter idempotency key.',
              type: 'sdk.rtc_room_preparing',
              requestId: response.requestId,
              httpStatus: response.statusCode,
              retryAfterMs: clampedMs,
              isRetryable: true,
            );
          }

          currentAttemptKey = nextKey;
          await _runTracked(
            (OneSayCancelToken cancelToken) =>
                _sleep(Duration(milliseconds: clampedMs), cancelToken),
          );
          _assertNotCleared();
      }
    }

    throw OneSayError(
      code: OneSayErrorCode.serviceUnavailable,
      rawCode: OneSayErrorCode.serviceUnavailable.wireCode,
      message: 'Room preparation did not complete.',
      type: 'sdk.rtc_room_preparing',
      isRetryable: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Mode C: Device-Initiated Agent Call (ZERO OneSay-Registry-Digest + 202 retry)
  // ---------------------------------------------------------------------------

  Future<OneSayTokenResponse> _fetchDevice({
    required OneSayDeviceTokenMode mode,
    required String? participantNameOverride,
  }) async {
    _assertNotCleared();
    if (mode.deviceId.isEmpty) {
      throw OneSayError.invalidInput('deviceId must not be empty.');
    }
    if (mode.agentProfile.trim().isEmpty) {
      throw OneSayError.invalidInput('agentProfile must not be empty.');
    }

    final String baseKey = _nextIdempotencyKey(
      initialKey: mode.idempotencyKey,
      isDelegated: false,
    );
    final OneSayControlClient client = OneSayControlClient.forDevice(
      environment: mode.environment,
      deviceAccessTokenProvider: mode.deviceAccessTokenProvider,
      transport: _transport,
    );
    final DeviceAgentCallStartRequest req = DeviceAgentCallStartRequest(
      agentProfile: mode.agentProfile,
      sourceId: mode.sourceId,
    );

    String currentAttemptKey = baseKey;
    String? preparingRoomId;
    for (int attempt = 0; attempt <= maxRoomPreparationAttempts; attempt++) {
      _assertNotCleared();
      final String requestAttemptKey = currentAttemptKey;
      final OneSayResponse<OneSayDeviceAgentCallStartResult> response = await _runTracked(
        (OneSayCancelToken cancelToken) => client.startDeviceAgentCall(
          deviceId: mode.deviceId,
          request: req,
          idempotencyKey: requestAttemptKey,
          cancelToken: cancelToken,
        ),
      );

      _assertNotCleared();

      final OneSayDeviceAgentCallStartResult result = response.value;
      switch (result) {
        case OneSayDeviceAgentCallStarted(:final DeviceAgentCallResource call):
          if (call.roomId.isEmpty) {
            throw OneSayError.responseInvalid(
              'Device agent call response is missing room_id.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          if (call.connection.roomId != call.roomId) {
            throw OneSayError.responseInvalid(
              'Device agent call connection.room_id does not match room_id.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          if (preparingRoomId != null && call.roomId != preparingRoomId) {
            throw OneSayError.responseInvalid(
              'Device agent call admission targeted a different room than preparation.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          if (!_isAdmittedConnectionState(call.connection.state) ||
              call.connection.revokedAt != null) {
            throw OneSayError.responseInvalid(
              "Device agent call returned non-connectable state '${call.connection.state}'.",
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          final (String serverUrl, String participantToken) = _validateConnectionMaterial(
            call.connection.connectionMaterial,
            httpStatus: response.statusCode,
            requestId: response.requestId,
          );
          final OneSayVisitorConsentSnapshot? consentSnapshot =
              OneSayVisitorConsentSnapshot.parseFromJwtClaims(participantToken);
          _assertNotCleared();
          _lastAdmission = OneSayAdmissionSnapshot(
            roomId: call.roomId,
            connectionId: call.connection.connectionId,
            participantId: call.connection.participantId,
            connectionGeneration: call.connection.connectionGeneration,
            consent: consentSnapshot,
            capabilities: call.connection.capabilities,
            microphonePublicationId: call.publication.publicationId,
          );
          if (consentSnapshot != null) {
            _consentStateMachine?.apply(consentSnapshot);
          }
          return OneSayTokenResponse(
            serverUrl: serverUrl,
            participantToken: participantToken,
            participantName: participantNameOverride,
            roomName: call.roomId,
          );

        case OneSayDeviceAgentCallPreparing(:final RTCRoomPreparationAcceptedResource preparation):
          if (preparation.roomId.isEmpty) {
            throw OneSayError.responseInvalid(
              'Device room preparation response is missing room_id.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          if (preparingRoomId != null && preparation.roomId != preparingRoomId) {
            throw OneSayError.responseInvalid(
              'Device room preparation response changed room_id across retries.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          if (preparation.state != 'preparing' || preparation.retryAfterMs < 1) {
            throw OneSayError.responseInvalid(
              'Device room preparation response has invalid state or retry_after_ms.',
              httpStatus: response.statusCode,
              requestId: response.requestId,
            );
          }
          preparingRoomId = preparation.roomId;
          final int clampedMs = preparation.retryAfterMs > maxRoomPreparationRetryDelayMs
              ? maxRoomPreparationRetryDelayMs
              : preparation.retryAfterMs;
          if (attempt >= maxRoomPreparationAttempts) {
            throw OneSayError(
              code: OneSayErrorCode.serviceUnavailable,
              rawCode: OneSayErrorCode.serviceUnavailable.wireCode,
              message: 'Device room preparation did not complete within maximum retry attempts.',
              type: 'sdk.rtc_room_preparing',
              requestId: response.requestId,
              httpStatus: response.statusCode,
              retryAfterMs: clampedMs,
              isRetryable: true,
            );
          }
          final String nextKey;
          try {
            nextKey = OneSayIdempotency.deriveRoomPreparationKey(
              baseKey: baseKey,
              attempt: attempt + 1,
            );
          } on OneSayError {
            throw OneSayError(
              code: OneSayErrorCode.serviceUnavailable,
              rawCode: OneSayErrorCode.serviceUnavailable.wireCode,
              message: 'Device room is preparing; retry with a shorter idempotency key.',
              type: 'sdk.rtc_room_preparing',
              requestId: response.requestId,
              httpStatus: response.statusCode,
              retryAfterMs: clampedMs,
              isRetryable: true,
            );
          }
          currentAttemptKey = nextKey;
          await _runTracked(
            (OneSayCancelToken cancelToken) =>
                _sleep(Duration(milliseconds: clampedMs), cancelToken),
          );
          _assertNotCleared();
      }
    }

    throw OneSayError(
      code: OneSayErrorCode.serviceUnavailable,
      rawCode: OneSayErrorCode.serviceUnavailable.wireCode,
      message: 'Device room preparation did not complete.',
      type: 'sdk.rtc_room_preparing',
      isRetryable: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  void _assertNotCleared() {
    if (_cleared) {
      throw OneSayError.cancelled();
    }
  }

  String _nextIdempotencyKey({required String? initialKey, required bool isDelegated}) {
    if (!_usedInitialKey) {
      final String validated = initialKey != null
          ? OneSayIdempotency.validate(initialKey)
          : OneSayIdempotency.validate(_idempotencyKeyGenerator());
      _usedInitialKey = true;
      return validated;
    }
    if (isDelegated && initialKey != null) {
      return OneSayIdempotency.validate(initialKey);
    }
    return OneSayIdempotency.validate(_idempotencyKeyGenerator());
  }

  String _resolveRequestKey({required String? explicit}) {
    if (explicit != null) {
      return OneSayIdempotency.validate(explicit);
    }
    return OneSayIdempotency.validate(_idempotencyKeyGenerator());
  }

  Future<T> _runTracked<T>(Future<T> Function(OneSayCancelToken cancelToken) operation) async {
    _assertNotCleared();
    final OneSayCancelToken token = OneSayCancelToken();
    _activeTokens.add(token);
    try {
      return await operation(token);
    } finally {
      _activeTokens.remove(token);
    }
  }

  (String, String) _validateConnectionMaterial(
    RTCConnectionMaterial material, {
    required int? httpStatus,
    required String? requestId,
  }) {
    if (material.type != 'livekit.v1') {
      throw OneSayError.responseInvalid(
        "Unsupported RTC connection material type '${material.type}'.",
        httpStatus: httpStatus,
        requestId: requestId,
      );
    }
    final String trimmedUrl = material.serverUrl.trim();
    final Uri? parsed = Uri.tryParse(trimmedUrl);
    if (trimmedUrl.isEmpty ||
        trimmedUrl.length > 2048 ||
        parsed == null ||
        !parsed.hasScheme ||
        !parsed.hasAuthority ||
        parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty ||
        parsed.authority.contains('@') ||
        parsed.hasQuery ||
        parsed.hasFragment) {
      throw OneSayError.responseInvalid(
        'RTC connection material server_url is invalid.',
        httpStatus: httpStatus,
        requestId: requestId,
      );
    }
    final String scheme = parsed.scheme.toLowerCase();
    final String host = parsed.host.toLowerCase();
    final bool isLoopback =
        host == 'localhost' || host == '127.0.0.1' || host == '::1' || host == '[::1]';
    if (!(scheme == 'wss' || (scheme == 'ws' && isLoopback))) {
      throw OneSayError.responseInvalid(
        'RTC connection material server_url must use wss:// (or loopback ws://).',
        httpStatus: httpStatus,
        requestId: requestId,
      );
    }

    // Deliberately NEVER inspects or rejects JWT expiry against local device wall clock:
    // the realtime server validates token expiry authoritatively.
    final String token = material.accessToken.trim();
    if (!_isValidThreeSegmentJwt(token)) {
      throw OneSayError.responseInvalid(
        'RTC connection material access_token is not a valid 3-segment JWT.',
        httpStatus: httpStatus,
        requestId: requestId,
      );
    }
    return (trimmedUrl, token);
  }

  void _updateAdmissionConsent(VisitorContentConsentResource resource) {
    final OneSayVisitorConsentSnapshot? nextConsent = OneSayVisitorConsentSnapshot.parse(
      state: resource.state,
      epoch: resource.consentEpoch,
    );
    if (nextConsent == null) return;
    _consentStateMachine?.apply(nextConsent);
    final OneSayAdmissionSnapshot? existing = _lastAdmission;
    if (existing == null) return;
    final OneSayConsentReducer reducer = OneSayConsentReducer(initial: existing.consent);
    if (reducer.apply(nextConsent)) {
      _lastAdmission = existing.copyWithConsent(reducer.current);
    }
  }

  static Future<void> _defaultCancellableSleep(
    Duration duration,
    OneSayCancelToken cancelToken,
  ) {
    if (cancelToken.isCancelled) {
      return Future<void>.error(OneSayError.cancelled());
    }
    final Completer<void> completer = Completer<void>();
    Timer? timer;
    late final void Function() removeListener;
    removeListener = cancelToken.addListener(() {
      timer?.cancel();
      if (!completer.isCompleted) {
        completer.completeError(OneSayError.cancelled());
      }
    });
    timer = Timer(duration, () {
      removeListener();
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    return completer.future;
  }

  static void _validateDisplayName(String displayName) {
    final String trimmed = displayName.trim();
    if (trimmed.isEmpty || displayName.length > 64) {
      throw OneSayError.invalidInput('displayName must be 1 to 64 printable characters.');
    }
    for (int i = 0; i < displayName.length; i++) {
      final int code = displayName.codeUnitAt(i);
      if (code < 0x20 || code == 0x7F) {
        throw OneSayError.invalidInput('displayName must not contain control characters.');
      }
    }
  }

  static bool _isValidGuestSecret(String value) {
    if (value.length != _guestSecretLength) return false;
    for (int i = 0; i < value.length; i++) {
      final int c = value.codeUnitAt(i);
      final bool ok = (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          (c >= 0x30 && c <= 0x39) ||
          c == 0x2D ||
          c == 0x5F;
      if (!ok) return false;
    }
    return true;
  }

  static bool _isAdmittedConnectionState(String state) =>
      state == 'prepared' || state == 'active';

  static bool _isValidThreeSegmentJwt(String token) {
    if (token.isEmpty || token.length > 8192) return false;
    final List<String> segments = token.split('.');
    if (segments.length != 3) return false;
    for (final String segment in segments) {
      if (segment.isEmpty) return false;
      for (int i = 0; i < segment.length; i++) {
        final int c = segment.codeUnitAt(i);
        final bool ok = (c >= 0x41 && c <= 0x5A) ||
            (c >= 0x61 && c <= 0x7A) ||
            (c >= 0x30 && c <= 0x39) ||
            c == 0x2D ||
            c == 0x5F;
        if (!ok) return false;
      }
    }
    return true;
  }
}

/// Top-level convenience post-disconnect diagnostic helper.
/// Call strictly AFTER stock LiveKit `Room` disconnects to inspect OneSay business `end_reason`.
Future<OneSayCallEndReason?> fetchCallEndReason(
  OneSayTokenSourceCore tokenSourceCore, {
  String? roomId,
  String? connectionId,
}) {
  return tokenSourceCore.fetchCallEndReason(
    roomId: roomId,
    connectionId: connectionId,
  );
}
