// Generated from OneSay canonical specs (SHA-256: 420a29b11204e51c46186cd6f814146ba35c8abce5808ab228c44376cb5c8ca9). DO NOT EDIT.

String _asString(Object? value, String key) {
  if (value is String) return value;
  throw FormatException('Expected String for "$key"');
}

bool _asBool(Object? value, String key) {
  if (value is bool) return value;
  throw FormatException('Expected bool for "$key"');
}

int _asInt(Object? value, String key) {
  if (value is int) return value;
  throw FormatException('Expected int for "$key"');
}

List<Object?> _asList(Object? value, String key) {
  if (value is List) return List<Object?>.from(value);
  throw FormatException('Expected List for "$key"');
}

Map<String, Object?> _asJsonMap(Object? value, String key) {
  if (value is Map) {
    return value.map<String, Object?>((Object? k, Object? v) => MapEntry<String, Object?>(k.toString(), v));
  }
  throw FormatException('Expected Map<String, Object?> for "$key"');
}

Map<String, String> _asStringMap(Object? value, String key) {
  final Map<String, Object?> raw = _asJsonMap(value, key);
  return raw.map<String, String>((String k, Object? v) => MapEntry<String, String>(k, _asString(v, '$key.$k')));
}

String _requireString(Map<String, Object?> json, String key) => _asString(json[key], key);
String? _optionalString(Map<String, Object?> json, String key) => json[key] == null ? null : _asString(json[key], key);
bool _requireBool(Map<String, Object?> json, String key) => _asBool(json[key], key);
bool? _optionalBool(Map<String, Object?> json, String key) => json[key] == null ? null : _asBool(json[key], key);
int _requireInt(Map<String, Object?> json, String key) => _asInt(json[key], key);
int? _optionalInt(Map<String, Object?> json, String key) => json[key] == null ? null : _asInt(json[key], key);
List<Object?> _requireList(Map<String, Object?> json, String key) => _asList(json[key], key);
List<Object?>? _optionalList(Map<String, Object?> json, String key) => json[key] == null ? null : _asList(json[key], key);
Map<String, Object?> _requireJsonMap(Map<String, Object?> json, String key) => _asJsonMap(json[key], key);
Map<String, Object?>? _optionalJsonMap(Map<String, Object?> json, String key) => json[key] == null ? null : _asJsonMap(json[key], key);
Map<String, String> _requireStringMap(Map<String, Object?> json, String key) => _asStringMap(json[key], key);

/// Source schema: VisitorContentConsentResource.properties.state
enum VisitorContentConsentState {
  granted('granted'),
  denied('denied'),
  withdrawn('withdrawn');

  const VisitorContentConsentState(this.wireValue);

  final String wireValue;

  String toJson() => wireValue;

  static VisitorContentConsentState fromWireValue(String value) {
    for (final VisitorContentConsentState item in values) {
      if (item.wireValue == value) return item;
    }
    throw FormatException('Unknown VisitorContentConsentState value: $value');
  }
}

/// Source schema: ErrorEnvelope.properties.error
final class OneSayErrorDetail {
  const OneSayErrorDetail({
    required this.code,
    required this.message,
    required this.type,
    required this.requestId,
    required this.retryable,
    this.details,
  });

  final String code;
  final String message;
  final String type;
  final String requestId;
  final bool retryable;
  final Map<String, Object?>? details;

  factory OneSayErrorDetail.fromJson(Map<String, Object?> json) {
    return OneSayErrorDetail(
      code: _requireString(json, 'code'),
      message: _requireString(json, 'message'),
      type: _requireString(json, 'type'),
      requestId: _requireString(json, 'request_id'),
      retryable: _requireBool(json, 'retryable'),
      details: _optionalJsonMap(json, 'details'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['code'] = code;
    out['message'] = message;
    out['type'] = type;
    out['request_id'] = requestId;
    out['retryable'] = retryable;
    final Map<String, Object?>? detailsValue = details;
    if (detailsValue != null) {
      out['details'] = Map<String, Object?>.from(detailsValue);
    }
    return out;
  }
}

/// Source schema: ErrorEnvelope
final class OneSayErrorEnvelope {
  const OneSayErrorEnvelope({
    required this.error,
  });

  final OneSayErrorDetail error;

  factory OneSayErrorEnvelope.fromJson(Map<String, Object?> json) {
    return OneSayErrorEnvelope(
      error: OneSayErrorDetail.fromJson(_requireJsonMap(json, 'error')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['error'] = error.toJson();
    return out;
  }
}

/// Source schema: VisitorContentConsentDecisionInput
final class VisitorContentConsentDecisionInput {
  const VisitorContentConsentDecisionInput({
    required this.decision,
    this.noticeVersion,
  });

  final String decision;
  final String? noticeVersion;

  factory VisitorContentConsentDecisionInput.fromJson(Map<String, Object?> json) {
    return VisitorContentConsentDecisionInput(
      decision: _requireString(json, 'decision'),
      noticeVersion: _optionalString(json, 'notice_version'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['decision'] = decision;
    final String? noticeVersionValue = noticeVersion;
    if (noticeVersionValue != null) {
      out['notice_version'] = noticeVersionValue;
    }
    return out;
  }
}

/// Source schema: JoinAgentCallRequest
final class AgentCallJoinRequest {
  const AgentCallJoinRequest({
    required this.joinSecret,
    required this.displayName,
    this.rejoinSecret,
    this.visitorContentConsent,
  });

  final String joinSecret;
  final String displayName;
  final String? rejoinSecret;
  final VisitorContentConsentDecisionInput? visitorContentConsent;

  factory AgentCallJoinRequest.fromJson(Map<String, Object?> json) {
    return AgentCallJoinRequest(
      joinSecret: _requireString(json, 'join_secret'),
      displayName: _requireString(json, 'display_name'),
      rejoinSecret: _optionalString(json, 'rejoin_secret'),
      visitorContentConsent: json['visitor_content_consent'] == null ? null : VisitorContentConsentDecisionInput.fromJson(_requireJsonMap(json, 'visitor_content_consent')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['join_secret'] = joinSecret;
    out['display_name'] = displayName;
    final String? rejoinSecretValue = rejoinSecret;
    if (rejoinSecretValue != null) {
      out['rejoin_secret'] = rejoinSecretValue;
    }
    final VisitorContentConsentDecisionInput? visitorContentConsentValue = visitorContentConsent;
    if (visitorContentConsentValue != null) {
      out['visitor_content_consent'] = visitorContentConsentValue.toJson();
    }
    return out;
  }
}

/// Source schema: RTCConnectionMaterial
final class RTCConnectionMaterial {
  const RTCConnectionMaterial({
    required this.type,
    required this.serverUrl,
    required this.accessToken,
    required this.expiresAt,
  });

  final String type;
  final String serverUrl;
  final String accessToken;
  final String expiresAt;

  factory RTCConnectionMaterial.fromJson(Map<String, Object?> json) {
    return RTCConnectionMaterial(
      type: _requireString(json, 'type'),
      serverUrl: _requireString(json, 'server_url'),
      accessToken: _requireString(json, 'access_token'),
      expiresAt: _requireString(json, 'expires_at'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['type'] = type;
    out['server_url'] = serverUrl;
    out['access_token'] = accessToken;
    out['expires_at'] = expiresAt;
    return out;
  }
}

/// Source schema: RTCConnectionCapabilities
final class RTCConnectionCapabilities {
  const RTCConnectionCapabilities({
    required this.audio,
    required this.dataPackets,
    required this.dataTracks,
    required this.e2ee,
  });

  final bool audio;
  final bool dataPackets;
  final bool dataTracks;
  final bool e2ee;

  factory RTCConnectionCapabilities.fromJson(Map<String, Object?> json) {
    return RTCConnectionCapabilities(
      audio: _requireBool(json, 'audio'),
      dataPackets: _requireBool(json, 'data_packets'),
      dataTracks: _requireBool(json, 'data_tracks'),
      e2ee: _requireBool(json, 'e2ee'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['audio'] = audio;
    out['data_packets'] = dataPackets;
    out['data_tracks'] = dataTracks;
    out['e2ee'] = e2ee;
    return out;
  }
}

/// Source schema: RTCPublicationBindingMaterial
final class RTCPublicationBindingMaterial {
  const RTCPublicationBindingMaterial({
    required this.type,
    required this.bindHandle,
    required this.expiresAt,
  });

  final String type;
  final String bindHandle;
  final String expiresAt;

  factory RTCPublicationBindingMaterial.fromJson(Map<String, Object?> json) {
    return RTCPublicationBindingMaterial(
      type: _requireString(json, 'type'),
      bindHandle: _requireString(json, 'bind_handle'),
      expiresAt: _requireString(json, 'expires_at'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['type'] = type;
    out['bind_handle'] = bindHandle;
    out['expires_at'] = expiresAt;
    return out;
  }
}

/// Source schema: AgentCallJoinResource.properties.microphone_publication
final class RTCMicrophonePublication {
  const RTCMicrophonePublication({
    required this.publicationId,
    required this.bindingMaterial,
  });

  final String publicationId;
  final RTCPublicationBindingMaterial bindingMaterial;

  factory RTCMicrophonePublication.fromJson(Map<String, Object?> json) {
    return RTCMicrophonePublication(
      publicationId: _requireString(json, 'publication_id'),
      bindingMaterial: RTCPublicationBindingMaterial.fromJson(_requireJsonMap(json, 'binding_material')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['publication_id'] = publicationId;
    out['binding_material'] = bindingMaterial.toJson();
    return out;
  }
}

/// Source schema: AgentCallJoinResource
final class AgentCallJoinResource {
  const AgentCallJoinResource({
    required this.agentCallLinkId,
    required this.connectionId,
    required this.roomId,
    required this.participantId,
    required this.serviceKind,
    required this.connectionGeneration,
    required this.state,
    required this.expiresAt,
    this.revokedAt,
    required this.connectionMaterial,
    required this.capabilities,
    required this.microphonePublication,
    this.rejoinSecret,
    this.contentConsentState,
    this.contentConsentEpoch,
  });

  final String agentCallLinkId;
  final String connectionId;
  final String roomId;
  final String participantId;
  final String serviceKind;
  final int connectionGeneration;
  final String state;
  final String expiresAt;
  final String? revokedAt;
  final RTCConnectionMaterial connectionMaterial;
  final RTCConnectionCapabilities capabilities;
  final RTCMicrophonePublication microphonePublication;
  final String? rejoinSecret;
  final VisitorContentConsentState? contentConsentState;
  final int? contentConsentEpoch;

  factory AgentCallJoinResource.fromJson(Map<String, Object?> json) {
    return AgentCallJoinResource(
      agentCallLinkId: _requireString(json, 'agent_call_link_id'),
      connectionId: _requireString(json, 'connection_id'),
      roomId: _requireString(json, 'room_id'),
      participantId: _requireString(json, 'participant_id'),
      serviceKind: _requireString(json, 'service_kind'),
      connectionGeneration: _requireInt(json, 'connection_generation'),
      state: _requireString(json, 'state'),
      expiresAt: _requireString(json, 'expires_at'),
      revokedAt: _optionalString(json, 'revoked_at'),
      connectionMaterial: RTCConnectionMaterial.fromJson(_requireJsonMap(json, 'connection_material')),
      capabilities: RTCConnectionCapabilities.fromJson(_requireJsonMap(json, 'capabilities')),
      microphonePublication: RTCMicrophonePublication.fromJson(_requireJsonMap(json, 'microphone_publication')),
      rejoinSecret: _optionalString(json, 'rejoin_secret'),
      contentConsentState: _optionalString(json, 'content_consent_state') == null ? null : VisitorContentConsentState.fromWireValue(_requireString(json, 'content_consent_state')),
      contentConsentEpoch: _optionalInt(json, 'content_consent_epoch'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['agent_call_link_id'] = agentCallLinkId;
    out['connection_id'] = connectionId;
    out['room_id'] = roomId;
    out['participant_id'] = participantId;
    out['service_kind'] = serviceKind;
    out['connection_generation'] = connectionGeneration;
    out['state'] = state;
    out['expires_at'] = expiresAt;
    final String? revokedAtValue = revokedAt;
    if (revokedAtValue != null) {
      out['revoked_at'] = revokedAtValue;
    }
    out['connection_material'] = connectionMaterial.toJson();
    out['capabilities'] = capabilities.toJson();
    out['microphone_publication'] = microphonePublication.toJson();
    final String? rejoinSecretValue = rejoinSecret;
    if (rejoinSecretValue != null) {
      out['rejoin_secret'] = rejoinSecretValue;
    }
    final VisitorContentConsentState? contentConsentStateValue = contentConsentState;
    if (contentConsentStateValue != null) {
      out['content_consent_state'] = contentConsentStateValue.wireValue;
    }
    final int? contentConsentEpochValue = contentConsentEpoch;
    if (contentConsentEpochValue != null) {
      out['content_consent_epoch'] = contentConsentEpochValue;
    }
    return out;
  }
}

/// Source schema: AgentCallJoinResponse
final class AgentCallJoinResponse {
  const AgentCallJoinResponse({
    required this.data,
  });

  final AgentCallJoinResource data;

  factory AgentCallJoinResponse.fromJson(Map<String, Object?> json) {
    return AgentCallJoinResponse(
      data: AgentCallJoinResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: SeatSecretGrantVisitorContentConsentRequest
final class VisitorConsentRequest {
  const VisitorConsentRequest({
    required this.joinSecret,
    required this.rejoinSecret,
    this.noticeVersion,
  });

  final String joinSecret;
  final String rejoinSecret;
  final String? noticeVersion;

  factory VisitorConsentRequest.fromJson(Map<String, Object?> json) {
    return VisitorConsentRequest(
      joinSecret: _requireString(json, 'join_secret'),
      rejoinSecret: _requireString(json, 'rejoin_secret'),
      noticeVersion: _optionalString(json, 'notice_version'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['join_secret'] = joinSecret;
    out['rejoin_secret'] = rejoinSecret;
    final String? noticeVersionValue = noticeVersion;
    if (noticeVersionValue != null) {
      out['notice_version'] = noticeVersionValue;
    }
    return out;
  }
}

/// Source schema: SeatSecretWithdrawVisitorContentConsentRequest
final class VisitorConsentWithdrawRequest {
  const VisitorConsentWithdrawRequest({
    required this.joinSecret,
    required this.rejoinSecret,
  });

  final String joinSecret;
  final String rejoinSecret;

  factory VisitorConsentWithdrawRequest.fromJson(Map<String, Object?> json) {
    return VisitorConsentWithdrawRequest(
      joinSecret: _requireString(json, 'join_secret'),
      rejoinSecret: _requireString(json, 'rejoin_secret'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['join_secret'] = joinSecret;
    out['rejoin_secret'] = rejoinSecret;
    return out;
  }
}

/// Source schema: VisitorContentConsentResource
final class VisitorContentConsentResource {
  const VisitorContentConsentResource({
    required this.visitorContentConsentId,
    required this.roomId,
    this.agentCallLinkId,
    required this.purpose,
    required this.state,
    required this.consentEpoch,
    this.noticeVersion,
    this.grantedAt,
    this.withdrawnAt,
    required this.updatedAt,
  });

  final String visitorContentConsentId;
  final String roomId;
  final String? agentCallLinkId;
  final String purpose;
  final VisitorContentConsentState state;
  final int consentEpoch;
  final String? noticeVersion;
  final String? grantedAt;
  final String? withdrawnAt;
  final String updatedAt;

  factory VisitorContentConsentResource.fromJson(Map<String, Object?> json) {
    return VisitorContentConsentResource(
      visitorContentConsentId: _requireString(json, 'visitor_content_consent_id'),
      roomId: _requireString(json, 'room_id'),
      agentCallLinkId: _optionalString(json, 'agent_call_link_id'),
      purpose: _requireString(json, 'purpose'),
      state: VisitorContentConsentState.fromWireValue(_requireString(json, 'state')),
      consentEpoch: _requireInt(json, 'consent_epoch'),
      noticeVersion: _optionalString(json, 'notice_version'),
      grantedAt: _optionalString(json, 'granted_at'),
      withdrawnAt: _optionalString(json, 'withdrawn_at'),
      updatedAt: _requireString(json, 'updated_at'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['visitor_content_consent_id'] = visitorContentConsentId;
    out['room_id'] = roomId;
    final String? agentCallLinkIdValue = agentCallLinkId;
    if (agentCallLinkIdValue != null) {
      out['agent_call_link_id'] = agentCallLinkIdValue;
    }
    out['purpose'] = purpose;
    out['state'] = state.wireValue;
    out['consent_epoch'] = consentEpoch;
    final String? noticeVersionValue = noticeVersion;
    if (noticeVersionValue != null) {
      out['notice_version'] = noticeVersionValue;
    }
    final String? grantedAtValue = grantedAt;
    if (grantedAtValue != null) {
      out['granted_at'] = grantedAtValue;
    }
    final String? withdrawnAtValue = withdrawnAt;
    if (withdrawnAtValue != null) {
      out['withdrawn_at'] = withdrawnAtValue;
    }
    out['updated_at'] = updatedAt;
    return out;
  }
}

/// Source schema: VisitorContentConsentResponse
final class VisitorConsentResponse {
  const VisitorConsentResponse({
    required this.data,
  });

  final VisitorContentConsentResource data;

  factory VisitorConsentResponse.fromJson(Map<String, Object?> json) {
    return VisitorConsentResponse(
      data: VisitorContentConsentResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: RtcConnectionCreateInput.properties.agent
final class RTCConnectionAgentOptions {
  const RTCConnectionAgentOptions({
    required this.mode,
  });

  final String mode;

  factory RTCConnectionAgentOptions.fromJson(Map<String, Object?> json) {
    return RTCConnectionAgentOptions(
      mode: _requireString(json, 'mode'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['mode'] = mode;
    return out;
  }
}

/// Source schema: RtcConnectionCreateInput
final class RTCConnectionCreateRequest {
  const RTCConnectionCreateRequest({
    required this.roomId,
    required this.appSessionId,
    this.mediaEncryption,
    this.microphoneSourceId,
    this.agent,
  });

  final String roomId;
  final String appSessionId;
  final String? mediaEncryption;
  final String? microphoneSourceId;
  final RTCConnectionAgentOptions? agent;

  factory RTCConnectionCreateRequest.fromJson(Map<String, Object?> json) {
    return RTCConnectionCreateRequest(
      roomId: _requireString(json, 'room_id'),
      appSessionId: _requireString(json, 'app_session_id'),
      mediaEncryption: _optionalString(json, 'media_encryption'),
      microphoneSourceId: _optionalString(json, 'microphone_source_id'),
      agent: json['agent'] == null ? null : RTCConnectionAgentOptions.fromJson(_requireJsonMap(json, 'agent')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['room_id'] = roomId;
    out['app_session_id'] = appSessionId;
    final String? mediaEncryptionValue = mediaEncryption;
    if (mediaEncryptionValue != null) {
      out['media_encryption'] = mediaEncryptionValue;
    }
    final String? microphoneSourceIdValue = microphoneSourceId;
    if (microphoneSourceIdValue != null) {
      out['microphone_source_id'] = microphoneSourceIdValue;
    }
    final RTCConnectionAgentOptions? agentValue = agent;
    if (agentValue != null) {
      out['agent'] = agentValue.toJson();
    }
    return out;
  }
}

/// Source schema: RTCConnectionResource
final class RTCConnectionResource {
  const RTCConnectionResource({
    required this.connectionId,
    required this.roomId,
    required this.participantId,
    required this.appSessionId,
    required this.serviceKind,
    required this.connectionGeneration,
    required this.state,
    required this.expiresAt,
    this.revokedAt,
  });

  final String connectionId;
  final String roomId;
  final String participantId;
  final String appSessionId;
  final String serviceKind;
  final int connectionGeneration;
  final String state;
  final String expiresAt;
  final String? revokedAt;

  factory RTCConnectionResource.fromJson(Map<String, Object?> json) {
    return RTCConnectionResource(
      connectionId: _requireString(json, 'connection_id'),
      roomId: _requireString(json, 'room_id'),
      participantId: _requireString(json, 'participant_id'),
      appSessionId: _requireString(json, 'app_session_id'),
      serviceKind: _requireString(json, 'service_kind'),
      connectionGeneration: _requireInt(json, 'connection_generation'),
      state: _requireString(json, 'state'),
      expiresAt: _requireString(json, 'expires_at'),
      revokedAt: _optionalString(json, 'revoked_at'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['connection_id'] = connectionId;
    out['room_id'] = roomId;
    out['participant_id'] = participantId;
    out['app_session_id'] = appSessionId;
    out['service_kind'] = serviceKind;
    out['connection_generation'] = connectionGeneration;
    out['state'] = state;
    out['expires_at'] = expiresAt;
    final String? revokedAtValue = revokedAt;
    if (revokedAtValue != null) {
      out['revoked_at'] = revokedAtValue;
    }
    return out;
  }
}

/// Source schema: RTCConnectionResponse
final class RTCConnectionResponse {
  const RTCConnectionResponse({
    required this.data,
  });

  final RTCConnectionResource data;

  factory RTCConnectionResponse.fromJson(Map<String, Object?> json) {
    return RTCConnectionResponse(
      data: RTCConnectionResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: RTCConnectionAdmissionResource
final class RTCConnectionAdmissionResource {
  const RTCConnectionAdmissionResource({
    required this.connectionId,
    required this.roomId,
    required this.participantId,
    required this.appSessionId,
    required this.serviceKind,
    required this.connectionGeneration,
    required this.state,
    required this.expiresAt,
    this.revokedAt,
    required this.connectionMaterial,
    required this.capabilities,
    this.microphonePublication,
    this.agentExecutionId,
  });

  final String connectionId;
  final String roomId;
  final String participantId;
  final String appSessionId;
  final String serviceKind;
  final int connectionGeneration;
  final String state;
  final String expiresAt;
  final String? revokedAt;
  final RTCConnectionMaterial connectionMaterial;
  final RTCConnectionCapabilities capabilities;
  final RTCMicrophonePublication? microphonePublication;
  final String? agentExecutionId;

  factory RTCConnectionAdmissionResource.fromJson(Map<String, Object?> json) {
    return RTCConnectionAdmissionResource(
      connectionId: _requireString(json, 'connection_id'),
      roomId: _requireString(json, 'room_id'),
      participantId: _requireString(json, 'participant_id'),
      appSessionId: _requireString(json, 'app_session_id'),
      serviceKind: _requireString(json, 'service_kind'),
      connectionGeneration: _requireInt(json, 'connection_generation'),
      state: _requireString(json, 'state'),
      expiresAt: _requireString(json, 'expires_at'),
      revokedAt: _optionalString(json, 'revoked_at'),
      connectionMaterial: RTCConnectionMaterial.fromJson(_requireJsonMap(json, 'connection_material')),
      capabilities: RTCConnectionCapabilities.fromJson(_requireJsonMap(json, 'capabilities')),
      microphonePublication: json['microphone_publication'] == null ? null : RTCMicrophonePublication.fromJson(_requireJsonMap(json, 'microphone_publication')),
      agentExecutionId: _optionalString(json, 'agent_execution_id'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['connection_id'] = connectionId;
    out['room_id'] = roomId;
    out['participant_id'] = participantId;
    out['app_session_id'] = appSessionId;
    out['service_kind'] = serviceKind;
    out['connection_generation'] = connectionGeneration;
    out['state'] = state;
    out['expires_at'] = expiresAt;
    final String? revokedAtValue = revokedAt;
    if (revokedAtValue != null) {
      out['revoked_at'] = revokedAtValue;
    }
    out['connection_material'] = connectionMaterial.toJson();
    out['capabilities'] = capabilities.toJson();
    final RTCMicrophonePublication? microphonePublicationValue = microphonePublication;
    if (microphonePublicationValue != null) {
      out['microphone_publication'] = microphonePublicationValue.toJson();
    }
    final String? agentExecutionIdValue = agentExecutionId;
    if (agentExecutionIdValue != null) {
      out['agent_execution_id'] = agentExecutionIdValue;
    }
    return out;
  }
}

/// Source schema: RTCConnectionAdmissionResponse
final class RTCConnectionCreateResponse {
  const RTCConnectionCreateResponse({
    required this.data,
  });

  final RTCConnectionAdmissionResource data;

  factory RTCConnectionCreateResponse.fromJson(Map<String, Object?> json) {
    return RTCConnectionCreateResponse(
      data: RTCConnectionAdmissionResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: RTCRoomPreparationAcceptedResource
final class RTCRoomPreparationAcceptedResource {
  const RTCRoomPreparationAcceptedResource({
    required this.roomId,
    required this.state,
    required this.retryAfterMs,
  });

  final String roomId;
  final String state;
  final int retryAfterMs;

  factory RTCRoomPreparationAcceptedResource.fromJson(Map<String, Object?> json) {
    return RTCRoomPreparationAcceptedResource(
      roomId: _requireString(json, 'room_id'),
      state: _requireString(json, 'state'),
      retryAfterMs: _requireInt(json, 'retry_after_ms'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['room_id'] = roomId;
    out['state'] = state;
    out['retry_after_ms'] = retryAfterMs;
    return out;
  }
}

/// Source schema: RTCRoomPreparationAcceptedResponse
final class RTCRoomPreparationAcceptedResponse {
  const RTCRoomPreparationAcceptedResponse({
    required this.data,
  });

  final RTCRoomPreparationAcceptedResource data;

  factory RTCRoomPreparationAcceptedResponse.fromJson(Map<String, Object?> json) {
    return RTCRoomPreparationAcceptedResponse(
      data: RTCRoomPreparationAcceptedResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: RTCPublicationAdmissionResource
final class RTCPublicationAdmissionResource {
  const RTCPublicationAdmissionResource({
    required this.publicationId,
    required this.signalId,
    required this.roomId,
    required this.participantId,
    required this.sourceId,
    required this.connectionId,
    required this.connectionGeneration,
    required this.publicationGeneration,
    required this.profile,
    required this.mediaDirection,
    required this.desiredState,
    required this.state,
    required this.authorityExpiresAt,
    this.requestedEndAt,
    this.startedAt,
    this.endedAt,
    required this.bindingMaterial,
  });

  final String publicationId;
  final String signalId;
  final String roomId;
  final String participantId;
  final String sourceId;
  final String connectionId;
  final int connectionGeneration;
  final int publicationGeneration;
  final String profile;
  final String mediaDirection;
  final String desiredState;
  final String state;
  final String authorityExpiresAt;
  final String? requestedEndAt;
  final String? startedAt;
  final String? endedAt;
  final RTCPublicationBindingMaterial bindingMaterial;

  factory RTCPublicationAdmissionResource.fromJson(Map<String, Object?> json) {
    return RTCPublicationAdmissionResource(
      publicationId: _requireString(json, 'publication_id'),
      signalId: _requireString(json, 'signal_id'),
      roomId: _requireString(json, 'room_id'),
      participantId: _requireString(json, 'participant_id'),
      sourceId: _requireString(json, 'source_id'),
      connectionId: _requireString(json, 'connection_id'),
      connectionGeneration: _requireInt(json, 'connection_generation'),
      publicationGeneration: _requireInt(json, 'publication_generation'),
      profile: _requireString(json, 'profile'),
      mediaDirection: _requireString(json, 'media_direction'),
      desiredState: _requireString(json, 'desired_state'),
      state: _requireString(json, 'state'),
      authorityExpiresAt: _requireString(json, 'authority_expires_at'),
      requestedEndAt: _optionalString(json, 'requested_end_at'),
      startedAt: _optionalString(json, 'started_at'),
      endedAt: _optionalString(json, 'ended_at'),
      bindingMaterial: RTCPublicationBindingMaterial.fromJson(_requireJsonMap(json, 'binding_material')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['publication_id'] = publicationId;
    out['signal_id'] = signalId;
    out['room_id'] = roomId;
    out['participant_id'] = participantId;
    out['source_id'] = sourceId;
    out['connection_id'] = connectionId;
    out['connection_generation'] = connectionGeneration;
    out['publication_generation'] = publicationGeneration;
    out['profile'] = profile;
    out['media_direction'] = mediaDirection;
    out['desired_state'] = desiredState;
    out['state'] = state;
    out['authority_expires_at'] = authorityExpiresAt;
    final String? requestedEndAtValue = requestedEndAt;
    if (requestedEndAtValue != null) {
      out['requested_end_at'] = requestedEndAtValue;
    }
    final String? startedAtValue = startedAt;
    if (startedAtValue != null) {
      out['started_at'] = startedAtValue;
    }
    final String? endedAtValue = endedAt;
    if (endedAtValue != null) {
      out['ended_at'] = endedAtValue;
    }
    out['binding_material'] = bindingMaterial.toJson();
    return out;
  }
}

/// Source schema: RTCMediaKeyEpoch
final class RTCMediaKeyEntry {
  const RTCMediaKeyEntry({
    required this.epoch,
    required this.keyIndex,
    required this.startsAt,
    required this.endsAt,
    required this.key,
  });

  final int epoch;
  final int keyIndex;
  final String startsAt;
  final String endsAt;
  final String key;

  factory RTCMediaKeyEntry.fromJson(Map<String, Object?> json) {
    return RTCMediaKeyEntry(
      epoch: _requireInt(json, 'epoch'),
      keyIndex: _requireInt(json, 'key_index'),
      startsAt: _requireString(json, 'starts_at'),
      endsAt: _requireString(json, 'ends_at'),
      key: _requireString(json, 'key'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['epoch'] = epoch;
    out['key_index'] = keyIndex;
    out['starts_at'] = startsAt;
    out['ends_at'] = endsAt;
    out['key'] = key;
    return out;
  }
}

/// Source schema: RTCMediaKeyGeneration
final class RTCMediaKeyGeneration {
  const RTCMediaKeyGeneration({
    required this.keyGeneration,
    required this.keyIndex,
    required this.key,
  });

  final int keyGeneration;
  final int keyIndex;
  final String key;

  factory RTCMediaKeyGeneration.fromJson(Map<String, Object?> json) {
    return RTCMediaKeyGeneration(
      keyGeneration: _requireInt(json, 'key_generation'),
      keyIndex: _requireInt(json, 'key_index'),
      key: _requireString(json, 'key'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['key_generation'] = keyGeneration;
    out['key_index'] = keyIndex;
    out['key'] = key;
    return out;
  }
}

/// Source schema: RTCMediaKeySender
final class RTCMediaKeySender {
  const RTCMediaKeySender({
    required this.publisherIdentity,
    this.keys,
    this.currentKey,
  });

  final String publisherIdentity;
  final List<RTCMediaKeyEntry>? keys;
  final RTCMediaKeyGeneration? currentKey;

  factory RTCMediaKeySender.fromJson(Map<String, Object?> json) {
    return RTCMediaKeySender(
      publisherIdentity: _requireString(json, 'publisher_identity'),
      keys: _optionalList(json, 'keys')?.map<RTCMediaKeyEntry>((Object? item) => RTCMediaKeyEntry.fromJson(_asJsonMap(item, 'keys[]'))).toList(growable: false),
      currentKey: json['current_key'] == null ? null : RTCMediaKeyGeneration.fromJson(_requireJsonMap(json, 'current_key')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['publisher_identity'] = publisherIdentity;
    final List<RTCMediaKeyEntry>? keysValue = keys;
    if (keysValue != null) {
      out['keys'] = keysValue.map<Object?>((RTCMediaKeyEntry item) => item.toJson()).toList(growable: false);
    }
    final RTCMediaKeyGeneration? currentKeyValue = currentKey;
    if (currentKeyValue != null) {
      out['current_key'] = currentKeyValue.toJson();
    }
    return out;
  }
}

/// Source schema: RTCMediaKeyReceiver
final class RTCMediaKeyReceiver {
  const RTCMediaKeyReceiver({
    this.publicationId,
    required this.publisherIdentity,
    this.keys,
    this.currentKey,
  });

  final String? publicationId;
  final String publisherIdentity;
  final List<RTCMediaKeyEntry>? keys;
  final RTCMediaKeyGeneration? currentKey;

  factory RTCMediaKeyReceiver.fromJson(Map<String, Object?> json) {
    return RTCMediaKeyReceiver(
      publicationId: _optionalString(json, 'publication_id'),
      publisherIdentity: _requireString(json, 'publisher_identity'),
      keys: _optionalList(json, 'keys')?.map<RTCMediaKeyEntry>((Object? item) => RTCMediaKeyEntry.fromJson(_asJsonMap(item, 'keys[]'))).toList(growable: false),
      currentKey: json['current_key'] == null ? null : RTCMediaKeyGeneration.fromJson(_requireJsonMap(json, 'current_key')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    final String? publicationIdValue = publicationId;
    if (publicationIdValue != null) {
      out['publication_id'] = publicationIdValue;
    }
    out['publisher_identity'] = publisherIdentity;
    final List<RTCMediaKeyEntry>? keysValue = keys;
    if (keysValue != null) {
      out['keys'] = keysValue.map<Object?>((RTCMediaKeyEntry item) => item.toJson()).toList(growable: false);
    }
    final RTCMediaKeyGeneration? currentKeyValue = currentKey;
    if (currentKeyValue != null) {
      out['current_key'] = currentKeyValue.toJson();
    }
    return out;
  }
}

/// Source schema: RTCMediaKeysResource
final class RTCMediaKeysResource {
  const RTCMediaKeysResource({
    required this.connectionId,
    required this.connectionGeneration,
    required this.mediaEncryption,
    this.keyModel,
    required this.rootVersion,
    required this.issuedAt,
    this.expiresAt,
    this.sender,
    required this.receivers,
  });

  final String connectionId;
  final int connectionGeneration;
  final String mediaEncryption;
  final String? keyModel;
  final String rootVersion;
  final String issuedAt;
  final String? expiresAt;
  final RTCMediaKeySender? sender;
  final List<RTCMediaKeyReceiver> receivers;

  factory RTCMediaKeysResource.fromJson(Map<String, Object?> json) {
    return RTCMediaKeysResource(
      connectionId: _requireString(json, 'connection_id'),
      connectionGeneration: _requireInt(json, 'connection_generation'),
      mediaEncryption: _requireString(json, 'media_encryption'),
      keyModel: _optionalString(json, 'key_model'),
      rootVersion: _requireString(json, 'root_version'),
      issuedAt: _requireString(json, 'issued_at'),
      expiresAt: _optionalString(json, 'expires_at'),
      sender: json['sender'] == null ? null : RTCMediaKeySender.fromJson(_requireJsonMap(json, 'sender')),
      receivers: _requireList(json, 'receivers').map<RTCMediaKeyReceiver>((Object? item) => RTCMediaKeyReceiver.fromJson(_asJsonMap(item, 'receivers[]'))).toList(growable: false),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['connection_id'] = connectionId;
    out['connection_generation'] = connectionGeneration;
    out['media_encryption'] = mediaEncryption;
    final String? keyModelValue = keyModel;
    if (keyModelValue != null) {
      out['key_model'] = keyModelValue;
    }
    out['root_version'] = rootVersion;
    out['issued_at'] = issuedAt;
    final String? expiresAtValue = expiresAt;
    if (expiresAtValue != null) {
      out['expires_at'] = expiresAtValue;
    }
    final RTCMediaKeySender? senderValue = sender;
    if (senderValue != null) {
      out['sender'] = senderValue.toJson();
    }
    out['receivers'] = receivers.map<Object?>((RTCMediaKeyReceiver item) => item.toJson()).toList(growable: false);
    return out;
  }
}

/// Source schema: RTCMediaKeysResponse
final class RTCMediaKeysResponse {
  const RTCMediaKeysResponse({
    required this.data,
  });

  final RTCMediaKeysResource data;

  factory RTCMediaKeysResponse.fromJson(Map<String, Object?> json) {
    return RTCMediaKeysResponse(
      data: RTCMediaKeysResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: StartDeviceAgentCallRequest
final class DeviceAgentCallStartRequest {
  const DeviceAgentCallStartRequest({
    required this.agentProfile,
    this.sourceId,
  });

  final String agentProfile;
  final String? sourceId;

  factory DeviceAgentCallStartRequest.fromJson(Map<String, Object?> json) {
    return DeviceAgentCallStartRequest(
      agentProfile: _requireString(json, 'agent_profile'),
      sourceId: _optionalString(json, 'source_id'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['agent_profile'] = agentProfile;
    final String? sourceIdValue = sourceId;
    if (sourceIdValue != null) {
      out['source_id'] = sourceIdValue;
    }
    return out;
  }
}

/// Source schema: DeviceAgentCallResponse.properties.data
final class DeviceAgentCallResource {
  const DeviceAgentCallResource({
    required this.roomId,
    required this.appSessionId,
    required this.connection,
    required this.publication,
  });

  final String roomId;
  final String appSessionId;
  final RTCConnectionAdmissionResource connection;
  final RTCPublicationAdmissionResource publication;

  factory DeviceAgentCallResource.fromJson(Map<String, Object?> json) {
    return DeviceAgentCallResource(
      roomId: _requireString(json, 'room_id'),
      appSessionId: _requireString(json, 'app_session_id'),
      connection: RTCConnectionAdmissionResource.fromJson(_requireJsonMap(json, 'connection')),
      publication: RTCPublicationAdmissionResource.fromJson(_requireJsonMap(json, 'publication')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['room_id'] = roomId;
    out['app_session_id'] = appSessionId;
    out['connection'] = connection.toJson();
    out['publication'] = publication.toJson();
    return out;
  }
}

/// Source schema: DeviceAgentCallResponse
final class DeviceAgentCallResponse {
  const DeviceAgentCallResponse({
    required this.data,
  });

  final DeviceAgentCallResource data;

  factory DeviceAgentCallResponse.fromJson(Map<String, Object?> json) {
    return DeviceAgentCallResponse(
      data: DeviceAgentCallResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: DeviceAgentCallState
final class DeviceAgentCallState {
  const DeviceAgentCallState({
    required this.id,
    required this.state,
    required this.roomId,
    this.endReason,
  });

  final String id;
  final String state;
  final String roomId;
  final String? endReason;

  factory DeviceAgentCallState.fromJson(Map<String, Object?> json) {
    return DeviceAgentCallState(
      id: _requireString(json, 'id'),
      state: _requireString(json, 'state'),
      roomId: _requireString(json, 'room_id'),
      endReason: _optionalString(json, 'end_reason'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['id'] = id;
    out['state'] = state;
    out['room_id'] = roomId;
    final String? endReasonValue = endReason;
    if (endReasonValue != null) {
      out['end_reason'] = endReasonValue;
    }
    return out;
  }
}

/// Source schema: DeviceAgentCallListResponse
final class DeviceAgentCallListResponse {
  const DeviceAgentCallListResponse({
    required this.data,
  });

  final List<DeviceAgentCallState> data;

  factory DeviceAgentCallListResponse.fromJson(Map<String, Object?> json) {
    return DeviceAgentCallListResponse(
      data: _requireList(json, 'data').map<DeviceAgentCallState>((Object? item) => DeviceAgentCallState.fromJson(_asJsonMap(item, 'data[]'))).toList(growable: false),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.map<Object?>((DeviceAgentCallState item) => item.toJson()).toList(growable: false);
    return out;
  }
}

/// Source schema: DeviceResource
final class DeviceSummary {
  const DeviceSummary({
    required this.id,
    required this.projectId,
    required this.environmentId,
    required this.applicationId,
    required this.name,
    required this.model,
    required this.status,
    required this.firmwareVersion,
    required this.sdkVersion,
    required this.metadata,
    required this.createdAt,
    required this.updatedAt,
    this.lastSeenAt,
    this.revokedAt,
    this.callSetup,
    this.lastFirmwareUpdate,
  });

  final String id;
  final String projectId;
  final String environmentId;
  final String applicationId;
  final String name;
  final String model;
  final String status;
  final String firmwareVersion;
  final String sdkVersion;
  final Map<String, String> metadata;
  final String createdAt;
  final String updatedAt;
  final String? lastSeenAt;
  final String? revokedAt;
  final Map<String, Object?>? callSetup;
  final Map<String, Object?>? lastFirmwareUpdate;

  factory DeviceSummary.fromJson(Map<String, Object?> json) {
    return DeviceSummary(
      id: _requireString(json, 'id'),
      projectId: _requireString(json, 'project_id'),
      environmentId: _requireString(json, 'environment_id'),
      applicationId: _requireString(json, 'application_id'),
      name: _requireString(json, 'name'),
      model: _requireString(json, 'model'),
      status: _requireString(json, 'status'),
      firmwareVersion: _requireString(json, 'firmware_version'),
      sdkVersion: _requireString(json, 'sdk_version'),
      metadata: _requireStringMap(json, 'metadata'),
      createdAt: _requireString(json, 'created_at'),
      updatedAt: _requireString(json, 'updated_at'),
      lastSeenAt: _optionalString(json, 'last_seen_at'),
      revokedAt: _optionalString(json, 'revoked_at'),
      callSetup: _optionalJsonMap(json, 'call_setup'),
      lastFirmwareUpdate: _optionalJsonMap(json, 'last_firmware_update'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['id'] = id;
    out['project_id'] = projectId;
    out['environment_id'] = environmentId;
    out['application_id'] = applicationId;
    out['name'] = name;
    out['model'] = model;
    out['status'] = status;
    out['firmware_version'] = firmwareVersion;
    out['sdk_version'] = sdkVersion;
    out['metadata'] = Map<String, String>.from(metadata);
    out['created_at'] = createdAt;
    out['updated_at'] = updatedAt;
    final String? lastSeenAtValue = lastSeenAt;
    if (lastSeenAtValue != null) {
      out['last_seen_at'] = lastSeenAtValue;
    }
    final String? revokedAtValue = revokedAt;
    if (revokedAtValue != null) {
      out['revoked_at'] = revokedAtValue;
    }
    final Map<String, Object?>? callSetupValue = callSetup;
    if (callSetupValue != null) {
      out['call_setup'] = Map<String, Object?>.from(callSetupValue);
    }
    final Map<String, Object?>? lastFirmwareUpdateValue = lastFirmwareUpdate;
    if (lastFirmwareUpdateValue != null) {
      out['last_firmware_update'] = Map<String, Object?>.from(lastFirmwareUpdateValue);
    }
    return out;
  }
}

/// Source schema: DevicePageEnvelope
final class DeviceListResponse {
  const DeviceListResponse({
    required this.data,
    this.nextCursor,
    required this.hasMore,
  });

  final List<DeviceSummary> data;
  final String? nextCursor;
  final bool hasMore;

  factory DeviceListResponse.fromJson(Map<String, Object?> json) {
    return DeviceListResponse(
      data: _requireList(json, 'data').map<DeviceSummary>((Object? item) => DeviceSummary.fromJson(_asJsonMap(item, 'data[]'))).toList(growable: false),
      nextCursor: _optionalString(json, 'next_cursor'),
      hasMore: _requireBool(json, 'has_more'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.map<Object?>((DeviceSummary item) => item.toJson()).toList(growable: false);
    final String? nextCursorValue = nextCursor;
    if (nextCursorValue != null) {
      out['next_cursor'] = nextCursorValue;
    }
    out['has_more'] = hasMore;
    return out;
  }
}

/// Source schema: MyDeviceSummary
final class MyDeviceSummary {
  const MyDeviceSummary({
    required this.device,
    required this.organizationId,
    required this.organizationName,
    required this.projectName,
    required this.environmentKind,
    required this.isPersonalWorkspace,
    this.hardwareBoardFamily,
    this.hardwareShortId,
    this.pairedByUserId,
    this.standingDelegationActive,
  });

  final DeviceSummary device;
  final String organizationId;
  final String organizationName;
  final String projectName;
  final String environmentKind;
  final bool isPersonalWorkspace;
  final String? hardwareBoardFamily;
  final String? hardwareShortId;
  final String? pairedByUserId;
  final bool? standingDelegationActive;

  factory MyDeviceSummary.fromJson(Map<String, Object?> json) {
    return MyDeviceSummary(
      device: DeviceSummary.fromJson(_requireJsonMap(json, 'device')),
      organizationId: _requireString(json, 'organization_id'),
      organizationName: _requireString(json, 'organization_name'),
      projectName: _requireString(json, 'project_name'),
      environmentKind: _requireString(json, 'environment_kind'),
      isPersonalWorkspace: _requireBool(json, 'is_personal_workspace'),
      hardwareBoardFamily: _optionalString(json, 'hardware_board_family'),
      hardwareShortId: _optionalString(json, 'hardware_short_id'),
      pairedByUserId: _optionalString(json, 'paired_by_user_id'),
      standingDelegationActive: _optionalBool(json, 'standing_delegation_active'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['device'] = device.toJson();
    out['organization_id'] = organizationId;
    out['organization_name'] = organizationName;
    out['project_name'] = projectName;
    out['environment_kind'] = environmentKind;
    out['is_personal_workspace'] = isPersonalWorkspace;
    final String? hardwareBoardFamilyValue = hardwareBoardFamily;
    if (hardwareBoardFamilyValue != null) {
      out['hardware_board_family'] = hardwareBoardFamilyValue;
    }
    final String? hardwareShortIdValue = hardwareShortId;
    if (hardwareShortIdValue != null) {
      out['hardware_short_id'] = hardwareShortIdValue;
    }
    final String? pairedByUserIdValue = pairedByUserId;
    if (pairedByUserIdValue != null) {
      out['paired_by_user_id'] = pairedByUserIdValue;
    }
    final bool? standingDelegationActiveValue = standingDelegationActive;
    if (standingDelegationActiveValue != null) {
      out['standing_delegation_active'] = standingDelegationActiveValue;
    }
    return out;
  }
}

/// Source schema: MyDeviceListEnvelope
final class MyDeviceListResponse {
  const MyDeviceListResponse({
    required this.data,
  });

  final List<MyDeviceSummary> data;

  factory MyDeviceListResponse.fromJson(Map<String, Object?> json) {
    return MyDeviceListResponse(
      data: _requireList(json, 'data').map<MyDeviceSummary>((Object? item) => MyDeviceSummary.fromJson(_asJsonMap(item, 'data[]'))).toList(growable: false),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.map<Object?>((MyDeviceSummary item) => item.toJson()).toList(growable: false);
    return out;
  }
}

/// Source schema: ExchangeDeviceProvisioningRequest
final class DeviceProvisioningExchangeRequest {
  const DeviceProvisioningExchangeRequest({
    required this.provisioningCode,
  });

  final String provisioningCode;

  factory DeviceProvisioningExchangeRequest.fromJson(Map<String, Object?> json) {
    return DeviceProvisioningExchangeRequest(
      provisioningCode: _requireString(json, 'provisioning_code'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['provisioning_code'] = provisioningCode;
    return out;
  }
}

/// Source schema: DeviceCredentialMetadata
final class DeviceCredentialMetadata {
  const DeviceCredentialMetadata({
    required this.id,
    required this.prefix,
    required this.status,
    required this.scopes,
    required this.createdAt,
  });

  final String id;
  final String prefix;
  final String status;
  final List<String> scopes;
  final String createdAt;

  factory DeviceCredentialMetadata.fromJson(Map<String, Object?> json) {
    return DeviceCredentialMetadata(
      id: _requireString(json, 'id'),
      prefix: _requireString(json, 'prefix'),
      status: _requireString(json, 'status'),
      scopes: _requireList(json, 'scopes').map<String>((Object? item) => _asString(item, 'scopes[]')).toList(growable: false),
      createdAt: _requireString(json, 'created_at'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['id'] = id;
    out['prefix'] = prefix;
    out['status'] = status;
    out['scopes'] = List<String>.from(scopes);
    out['created_at'] = createdAt;
    return out;
  }
}

/// Source schema: DeviceCredentialResource
final class DeviceCredentialResource {
  const DeviceCredentialResource({
    required this.device,
    required this.credential,
    required this.deviceSecret,
  });

  final DeviceSummary device;
  final DeviceCredentialMetadata credential;
  final String deviceSecret;

  factory DeviceCredentialResource.fromJson(Map<String, Object?> json) {
    return DeviceCredentialResource(
      device: DeviceSummary.fromJson(_requireJsonMap(json, 'device')),
      credential: DeviceCredentialMetadata.fromJson(_requireJsonMap(json, 'credential')),
      deviceSecret: _requireString(json, 'device_secret'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['device'] = device.toJson();
    out['credential'] = credential.toJson();
    out['device_secret'] = deviceSecret;
    return out;
  }
}

/// Source schema: DeviceCredentialEnvelope
final class DeviceProvisioningExchangeResponse {
  const DeviceProvisioningExchangeResponse({
    required this.data,
  });

  final DeviceCredentialResource data;

  factory DeviceProvisioningExchangeResponse.fromJson(Map<String, Object?> json) {
    return DeviceProvisioningExchangeResponse(
      data: DeviceCredentialResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: DeviceAccessTokenEnvelope.properties.data
final class DeviceAccessTokenResource {
  const DeviceAccessTokenResource({
    required this.accessToken,
    required this.tokenType,
    required this.expiresAt,
  });

  final String accessToken;
  final String tokenType;
  final String expiresAt;

  factory DeviceAccessTokenResource.fromJson(Map<String, Object?> json) {
    return DeviceAccessTokenResource(
      accessToken: _requireString(json, 'access_token'),
      tokenType: _requireString(json, 'token_type'),
      expiresAt: _requireString(json, 'expires_at'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['access_token'] = accessToken;
    out['token_type'] = tokenType;
    out['expires_at'] = expiresAt;
    return out;
  }
}

/// Source schema: DeviceAccessTokenEnvelope
final class DeviceAccessTokenResponse {
  const DeviceAccessTokenResponse({
    required this.data,
  });

  final DeviceAccessTokenResource data;

  factory DeviceAccessTokenResponse.fromJson(Map<String, Object?> json) {
    return DeviceAccessTokenResponse(
      data: DeviceAccessTokenResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: CreateDevicePairingSessionRequest
final class DevicePairingStartRequest {
  const DevicePairingStartRequest({
    required this.hardwareId,
    required this.boardFamily,
    required this.model,
    this.gatewayHost,
    this.firmwareVersion,
    this.hardwareVariant,
    this.applicationType,
  });

  final String hardwareId;
  final String boardFamily;
  final String model;
  final String? gatewayHost;
  final String? firmwareVersion;
  final String? hardwareVariant;
  final String? applicationType;

  factory DevicePairingStartRequest.fromJson(Map<String, Object?> json) {
    return DevicePairingStartRequest(
      hardwareId: _requireString(json, 'hardware_id'),
      boardFamily: _requireString(json, 'board_family'),
      model: _requireString(json, 'model'),
      gatewayHost: _optionalString(json, 'gateway_host'),
      firmwareVersion: _optionalString(json, 'firmware_version'),
      hardwareVariant: _optionalString(json, 'hardware_variant'),
      applicationType: _optionalString(json, 'application_type'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['hardware_id'] = hardwareId;
    out['board_family'] = boardFamily;
    out['model'] = model;
    final String? gatewayHostValue = gatewayHost;
    if (gatewayHostValue != null) {
      out['gateway_host'] = gatewayHostValue;
    }
    final String? firmwareVersionValue = firmwareVersion;
    if (firmwareVersionValue != null) {
      out['firmware_version'] = firmwareVersionValue;
    }
    final String? hardwareVariantValue = hardwareVariant;
    if (hardwareVariantValue != null) {
      out['hardware_variant'] = hardwareVariantValue;
    }
    final String? applicationTypeValue = applicationType;
    if (applicationTypeValue != null) {
      out['application_type'] = applicationTypeValue;
    }
    return out;
  }
}

/// Source schema: DevicePairingSessionResource
final class DevicePairingSessionResource {
  const DevicePairingSessionResource({
    required this.id,
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.hardwareShortId,
    required this.expiresIn,
    required this.interval,
    required this.expiresAt,
  });

  final String id;
  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final String verificationUriComplete;
  final String hardwareShortId;
  final int expiresIn;
  final int interval;
  final String expiresAt;

  factory DevicePairingSessionResource.fromJson(Map<String, Object?> json) {
    return DevicePairingSessionResource(
      id: _requireString(json, 'id'),
      deviceCode: _requireString(json, 'device_code'),
      userCode: _requireString(json, 'user_code'),
      verificationUri: _requireString(json, 'verification_uri'),
      verificationUriComplete: _requireString(json, 'verification_uri_complete'),
      hardwareShortId: _requireString(json, 'hardware_short_id'),
      expiresIn: _requireInt(json, 'expires_in'),
      interval: _requireInt(json, 'interval'),
      expiresAt: _requireString(json, 'expires_at'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['id'] = id;
    out['device_code'] = deviceCode;
    out['user_code'] = userCode;
    out['verification_uri'] = verificationUri;
    out['verification_uri_complete'] = verificationUriComplete;
    out['hardware_short_id'] = hardwareShortId;
    out['expires_in'] = expiresIn;
    out['interval'] = interval;
    out['expires_at'] = expiresAt;
    return out;
  }
}

/// Source schema: DevicePairingSessionEnvelope
final class DevicePairingStartResponse {
  const DevicePairingStartResponse({
    required this.data,
  });

  final DevicePairingSessionResource data;

  factory DevicePairingStartResponse.fromJson(Map<String, Object?> json) {
    return DevicePairingStartResponse(
      data: DevicePairingSessionResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: PollDevicePairingSessionRequest
final class DevicePairingPollRequest {
  const DevicePairingPollRequest({
    required this.deviceCode,
  });

  final String deviceCode;

  factory DevicePairingPollRequest.fromJson(Map<String, Object?> json) {
    return DevicePairingPollRequest(
      deviceCode: _requireString(json, 'device_code'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['device_code'] = deviceCode;
    return out;
  }
}

/// Source schema: DevicePairingPollResource
final class DevicePairingPollResource {
  const DevicePairingPollResource({
    required this.status,
    required this.interval,
    required this.expiresAt,
    this.deviceId,
    this.deviceSecret,
    this.controlApiUrl,
    this.gatewayHost,
    this.environmentId,
    this.projectId,
  });

  final String status;
  final int interval;
  final String expiresAt;
  final String? deviceId;
  final String? deviceSecret;
  final String? controlApiUrl;
  final String? gatewayHost;
  final String? environmentId;
  final String? projectId;

  factory DevicePairingPollResource.fromJson(Map<String, Object?> json) {
    return DevicePairingPollResource(
      status: _requireString(json, 'status'),
      interval: _requireInt(json, 'interval'),
      expiresAt: _requireString(json, 'expires_at'),
      deviceId: _optionalString(json, 'device_id'),
      deviceSecret: _optionalString(json, 'device_secret'),
      controlApiUrl: _optionalString(json, 'control_api_url'),
      gatewayHost: _optionalString(json, 'gateway_host'),
      environmentId: _optionalString(json, 'environment_id'),
      projectId: _optionalString(json, 'project_id'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['status'] = status;
    out['interval'] = interval;
    out['expires_at'] = expiresAt;
    final String? deviceIdValue = deviceId;
    if (deviceIdValue != null) {
      out['device_id'] = deviceIdValue;
    }
    final String? deviceSecretValue = deviceSecret;
    if (deviceSecretValue != null) {
      out['device_secret'] = deviceSecretValue;
    }
    final String? controlApiUrlValue = controlApiUrl;
    if (controlApiUrlValue != null) {
      out['control_api_url'] = controlApiUrlValue;
    }
    final String? gatewayHostValue = gatewayHost;
    if (gatewayHostValue != null) {
      out['gateway_host'] = gatewayHostValue;
    }
    final String? environmentIdValue = environmentId;
    if (environmentIdValue != null) {
      out['environment_id'] = environmentIdValue;
    }
    final String? projectIdValue = projectId;
    if (projectIdValue != null) {
      out['project_id'] = projectIdValue;
    }
    return out;
  }
}

/// Source schema: DevicePairingPollEnvelope
final class DevicePairingPollResponse {
  const DevicePairingPollResponse({
    required this.data,
  });

  final DevicePairingPollResource data;

  factory DevicePairingPollResponse.fromJson(Map<String, Object?> json) {
    return DevicePairingPollResponse(
      data: DevicePairingPollResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: DevicePairingWorkspaceSummary
final class DevicePairingWorkspaceSummary {
  const DevicePairingWorkspaceSummary({
    required this.organizationId,
    required this.organizationName,
    required this.isPersonal,
    required this.projectId,
    required this.projectName,
    required this.environmentId,
    required this.environmentKind,
  });

  final String organizationId;
  final String organizationName;
  final bool isPersonal;
  final String projectId;
  final String projectName;
  final String environmentId;
  final String environmentKind;

  factory DevicePairingWorkspaceSummary.fromJson(Map<String, Object?> json) {
    return DevicePairingWorkspaceSummary(
      organizationId: _requireString(json, 'organization_id'),
      organizationName: _requireString(json, 'organization_name'),
      isPersonal: _requireBool(json, 'is_personal'),
      projectId: _requireString(json, 'project_id'),
      projectName: _requireString(json, 'project_name'),
      environmentId: _requireString(json, 'environment_id'),
      environmentKind: _requireString(json, 'environment_kind'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['organization_id'] = organizationId;
    out['organization_name'] = organizationName;
    out['is_personal'] = isPersonal;
    out['project_id'] = projectId;
    out['project_name'] = projectName;
    out['environment_id'] = environmentId;
    out['environment_kind'] = environmentKind;
    return out;
  }
}

/// Source schema: DevicePairingLookupResource
final class DevicePairingLookupResource {
  const DevicePairingLookupResource({
    required this.sessionId,
    required this.status,
    this.applicationType,
    required this.boardFamily,
    required this.hardwareShortId,
    required this.model,
    this.firmwareVersion,
    this.hardwareVariant,
    required this.ownershipState,
    this.existingDeviceId,
    this.existingProjectId,
    this.existingEnvironmentId,
    required this.expiresAt,
    required this.workspaces,
  });

  final String sessionId;
  final String status;
  final String? applicationType;
  final String boardFamily;
  final String hardwareShortId;
  final String model;
  final String? firmwareVersion;
  final String? hardwareVariant;
  final String ownershipState;
  final String? existingDeviceId;
  final String? existingProjectId;
  final String? existingEnvironmentId;
  final String expiresAt;
  final List<DevicePairingWorkspaceSummary> workspaces;

  factory DevicePairingLookupResource.fromJson(Map<String, Object?> json) {
    return DevicePairingLookupResource(
      sessionId: _requireString(json, 'session_id'),
      status: _requireString(json, 'status'),
      applicationType: _optionalString(json, 'application_type'),
      boardFamily: _requireString(json, 'board_family'),
      hardwareShortId: _requireString(json, 'hardware_short_id'),
      model: _requireString(json, 'model'),
      firmwareVersion: _optionalString(json, 'firmware_version'),
      hardwareVariant: _optionalString(json, 'hardware_variant'),
      ownershipState: _requireString(json, 'ownership_state'),
      existingDeviceId: _optionalString(json, 'existing_device_id'),
      existingProjectId: _optionalString(json, 'existing_project_id'),
      existingEnvironmentId: _optionalString(json, 'existing_environment_id'),
      expiresAt: _requireString(json, 'expires_at'),
      workspaces: _requireList(json, 'workspaces').map<DevicePairingWorkspaceSummary>((Object? item) => DevicePairingWorkspaceSummary.fromJson(_asJsonMap(item, 'workspaces[]'))).toList(growable: false),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['session_id'] = sessionId;
    out['status'] = status;
    final String? applicationTypeValue = applicationType;
    if (applicationTypeValue != null) {
      out['application_type'] = applicationTypeValue;
    }
    out['board_family'] = boardFamily;
    out['hardware_short_id'] = hardwareShortId;
    out['model'] = model;
    final String? firmwareVersionValue = firmwareVersion;
    if (firmwareVersionValue != null) {
      out['firmware_version'] = firmwareVersionValue;
    }
    final String? hardwareVariantValue = hardwareVariant;
    if (hardwareVariantValue != null) {
      out['hardware_variant'] = hardwareVariantValue;
    }
    out['ownership_state'] = ownershipState;
    final String? existingDeviceIdValue = existingDeviceId;
    if (existingDeviceIdValue != null) {
      out['existing_device_id'] = existingDeviceIdValue;
    }
    final String? existingProjectIdValue = existingProjectId;
    if (existingProjectIdValue != null) {
      out['existing_project_id'] = existingProjectIdValue;
    }
    final String? existingEnvironmentIdValue = existingEnvironmentId;
    if (existingEnvironmentIdValue != null) {
      out['existing_environment_id'] = existingEnvironmentIdValue;
    }
    out['expires_at'] = expiresAt;
    out['workspaces'] = workspaces.map<Object?>((DevicePairingWorkspaceSummary item) => item.toJson()).toList(growable: false);
    return out;
  }
}

/// Source schema: DevicePairingLookupEnvelope
final class DevicePairingLookupResponse {
  const DevicePairingLookupResponse({
    required this.data,
  });

  final DevicePairingLookupResource data;

  factory DevicePairingLookupResponse.fromJson(Map<String, Object?> json) {
    return DevicePairingLookupResponse(
      data: DevicePairingLookupResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}

/// Source schema: ClaimDevicePairingSessionRequest
final class DevicePairingConfirmRequest {
  const DevicePairingConfirmRequest({
    required this.userCode,
    required this.workspaceMode,
    this.projectId,
    this.environmentId,
    this.deviceName,
    this.transferConfirmed,
    this.copyConfiguration,
  });

  final String userCode;
  final String workspaceMode;
  final String? projectId;
  final String? environmentId;
  final String? deviceName;
  final bool? transferConfirmed;
  final bool? copyConfiguration;

  factory DevicePairingConfirmRequest.fromJson(Map<String, Object?> json) {
    return DevicePairingConfirmRequest(
      userCode: _requireString(json, 'user_code'),
      workspaceMode: _requireString(json, 'workspace_mode'),
      projectId: _optionalString(json, 'project_id'),
      environmentId: _optionalString(json, 'environment_id'),
      deviceName: _optionalString(json, 'device_name'),
      transferConfirmed: _optionalBool(json, 'transfer_confirmed'),
      copyConfiguration: _optionalBool(json, 'copy_configuration'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['user_code'] = userCode;
    out['workspace_mode'] = workspaceMode;
    final String? projectIdValue = projectId;
    if (projectIdValue != null) {
      out['project_id'] = projectIdValue;
    }
    final String? environmentIdValue = environmentId;
    if (environmentIdValue != null) {
      out['environment_id'] = environmentIdValue;
    }
    final String? deviceNameValue = deviceName;
    if (deviceNameValue != null) {
      out['device_name'] = deviceNameValue;
    }
    final bool? transferConfirmedValue = transferConfirmed;
    if (transferConfirmedValue != null) {
      out['transfer_confirmed'] = transferConfirmedValue;
    }
    final bool? copyConfigurationValue = copyConfiguration;
    if (copyConfigurationValue != null) {
      out['copy_configuration'] = copyConfigurationValue;
    }
    return out;
  }
}

/// Source schema: DevicePairingClaimResource
final class DevicePairingClaimResource {
  const DevicePairingClaimResource({
    required this.sessionId,
    required this.status,
    required this.device,
    required this.organizationId,
    required this.projectId,
    required this.environmentId,
    required this.applicationId,
    this.sourceId,
    required this.reusedExistingDevice,
    required this.standingConsentRequired,
  });

  final String sessionId;
  final String status;
  final DeviceSummary device;
  final String organizationId;
  final String projectId;
  final String environmentId;
  final String applicationId;
  final String? sourceId;
  final bool reusedExistingDevice;
  final bool standingConsentRequired;

  factory DevicePairingClaimResource.fromJson(Map<String, Object?> json) {
    return DevicePairingClaimResource(
      sessionId: _requireString(json, 'session_id'),
      status: _requireString(json, 'status'),
      device: DeviceSummary.fromJson(_requireJsonMap(json, 'device')),
      organizationId: _requireString(json, 'organization_id'),
      projectId: _requireString(json, 'project_id'),
      environmentId: _requireString(json, 'environment_id'),
      applicationId: _requireString(json, 'application_id'),
      sourceId: _optionalString(json, 'source_id'),
      reusedExistingDevice: _requireBool(json, 'reused_existing_device'),
      standingConsentRequired: _requireBool(json, 'standing_consent_required'),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['session_id'] = sessionId;
    out['status'] = status;
    out['device'] = device.toJson();
    out['organization_id'] = organizationId;
    out['project_id'] = projectId;
    out['environment_id'] = environmentId;
    out['application_id'] = applicationId;
    final String? sourceIdValue = sourceId;
    if (sourceIdValue != null) {
      out['source_id'] = sourceIdValue;
    }
    out['reused_existing_device'] = reusedExistingDevice;
    out['standing_consent_required'] = standingConsentRequired;
    return out;
  }
}

/// Source schema: DevicePairingClaimEnvelope
final class DevicePairingConfirmResponse {
  const DevicePairingConfirmResponse({
    required this.data,
  });

  final DevicePairingClaimResource data;

  factory DevicePairingConfirmResponse.fromJson(Map<String, Object?> json) {
    return DevicePairingConfirmResponse(
      data: DevicePairingClaimResource.fromJson(_requireJsonMap(json, 'data')),
    );
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    out['data'] = data.toJson();
    return out;
  }
}
