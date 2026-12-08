import 'package:livekit_client/livekit_client.dart';
import 'package:onesay_core/onesay_core.dart';

/// Direct upstream `livekit_client` [TokenSourceConfigurable] implementation backed by
/// [OneSayTokenSourceCore].
///
/// Plug this directly into stock LiveKit `Session` or `Room.connect(url, token)` without
/// wrapping or hiding any upstream media, participant, data, or audio routing API.
/// Stock `livekit_client` remains the sole owner of native iOS and Android audio sessions.
final class OneSayTokenSource implements TokenSourceConfigurable {
  OneSayTokenSource({required this.core});

  /// Creates a Mode A guest Agent Call Link token source (`POST /v1/agent-calls/join`).
  factory OneSayTokenSource.guest({
    OneSayEnvironment environment = OneSayEnvironment.production,
    required String joinSecret,
    required String displayName,
    String? rejoinSecret,
    VisitorContentConsentDecisionInput? visitorContentConsent,
    String? protocolDigest,
    String? idempotencyKey,
    OneSayHttpTransport? transport,
    OneSayConsentStateMachine? consentStateMachine,
  }) {
    return OneSayTokenSource(
      core: OneSayTokenSourceCore(
        mode: OneSayGuestTokenMode(
          environment: environment,
          joinSecret: joinSecret,
          displayName: displayName,
          rejoinSecret: rejoinSecret,
          visitorContentConsent: visitorContentConsent,
          protocolDigest: protocolDigest,
          idempotencyKey: idempotencyKey,
        ),
        transport: transport,
        consentStateMachine: consentStateMachine,
      ),
    );
  }

  /// Creates a Mode B authenticated Room admission token source (`POST /v1/rtc/connections`).
  factory OneSayTokenSource.authenticated({
    required OneSayControlClient control,
    required String roomId,
    required String appSessionId,
    String? delegationId,
    String? mediaEncryption,
    String? microphoneSourceId,
    RTCConnectionAgentOptions? agent,
    String? idempotencyKey,
    OneSayConsentStateMachine? consentStateMachine,
  }) {
    return OneSayTokenSource(
      core: OneSayTokenSourceCore(
        mode: OneSayAuthenticatedTokenMode(
          control: control,
          roomId: roomId,
          appSessionId: appSessionId,
          delegationId: delegationId,
          mediaEncryption: mediaEncryption,
          microphoneSourceId: microphoneSourceId,
          agent: agent,
          idempotencyKey: idempotencyKey,
        ),
        transport: control.transport,
        consentStateMachine: consentStateMachine,
      ),
    );
  }

  /// Creates a Mode C Device-initiated Agent Call token source (`POST /v1/devices/{deviceId}/agent-calls`).
  factory OneSayTokenSource.device({
    OneSayEnvironment environment = OneSayEnvironment.production,
    required String deviceId,
    String agentProfile = OneSayTokenSourceCore.defaultDeviceAgentProfile,
    String? sourceId,
    required OneSayTokenProvider deviceAccessTokenProvider,
    String? idempotencyKey,
    OneSayHttpTransport? transport,
    OneSayConsentStateMachine? consentStateMachine,
  }) {
    return OneSayTokenSource(
      core: OneSayTokenSourceCore(
        mode: OneSayDeviceTokenMode(
          environment: environment,
          deviceId: deviceId,
          agentProfile: agentProfile,
          sourceId: sourceId,
          deviceAccessTokenProvider: deviceAccessTokenProvider,
          idempotencyKey: idempotencyKey,
        ),
        transport: transport,
        consentStateMachine: consentStateMachine,
      ),
    );
  }

  /// Platform-independent pre-join admission core.
  final OneSayTokenSourceCore core;

  /// Conforms directly to upstream `livekit_client` [TokenSourceConfigurable].
  @override
  Future<TokenSourceResponse> fetch(TokenRequestOptions options) async {
    final OneSayTokenResponse response = await core.fetch(
      participantNameOverride: options.participantName,
    );
    return TokenSourceResponse(
      serverUrl: response.serverUrl,
      participantToken: response.participantToken,
      participantName: response.participantName ?? options.participantName,
      roomName: response.roomName,
    );
  }

  /// Returns an upstream [CustomTokenSource] adapter delegating directly to [fetch].
  CustomTokenSource toCustomTokenSource() => CustomTokenSource(fetch);

  /// Fetches pre-join credentials for direct `room.connect(url, token)` composition.
  Future<OneSayTokenResponse> fetchCredentials({String? participantName}) =>
      core.fetch(participantNameOverride: participantName);

  /// Whether [clearSecrets] has been called on this token source.
  bool get isCleared => core.isCleared;

  /// Whether a guest `rejoin_secret` is currently cached in memory.
  bool get hasCachedRejoinSecret => core.hasCachedRejoinSecret;

  /// Latest non-secret admission metadata (`roomId`, `connectionId`, `consent`, etc.).
  OneSayAdmissionSnapshot? get lastAdmission => core.lastAdmission;

  /// Zeroizes all in-memory secrets (`join_secret`, `rejoin_secret`) and cancels in-flight fetches.
  /// Call on hangup and create a fresh [OneSayTokenSource] for the next call.
  void clearSecrets() => core.clearSecrets();

  /// Grants visitor content delivery consent using this guest token source's in-memory seat secrets.
  Future<VisitorContentConsentResource> grantVisitorConsent({
    String? noticeVersion,
    String? idempotencyKey,
  }) =>
      core.grantVisitorConsent(
        noticeVersion: noticeVersion,
        idempotencyKey: idempotencyKey,
      );

  /// Withdraws visitor content delivery consent using this guest token source's in-memory seat secrets.
  Future<VisitorContentConsentResource> withdrawVisitorConsent({
    String? idempotencyKey,
  }) =>
      core.withdrawVisitorConsent(idempotencyKey: idempotencyKey);

  /// Post-disconnect diagnostic helper invoked AFTER stock `Room` disconnects.
  Future<OneSayCallEndReason?> fetchCallEndReason({
    String? roomId,
    String? connectionId,
  }) =>
      core.fetchCallEndReason(roomId: roomId, connectionId: connectionId);
}
