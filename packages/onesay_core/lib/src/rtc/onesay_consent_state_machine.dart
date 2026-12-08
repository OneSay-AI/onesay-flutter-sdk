import 'dart:async';
import 'dart:convert';

import '../control/generated/generated_models.dart';

/// Canonical LiveKit participant attribute keys carrying visitor content delivery consent state.
abstract final class OneSayConsentAttributes {
  static const String contentDeliveryKey = 'onesay.consent.content_delivery';
  static const String epochKey = 'onesay.consent.epoch';
}

/// Immutable `(state, epoch)` snapshot for visitor conversation content delivery consent.
final class OneSayVisitorConsentSnapshot {
  const OneSayVisitorConsentSnapshot({
    required this.state,
    required this.epoch,
  });

  final VisitorContentConsentState state;
  final int epoch;

  /// Parses a valid `(state, epoch)` pair from typed optional fields.
  /// Rejects non-positive epochs (`epoch < 1`).
  static OneSayVisitorConsentSnapshot? parse({
    required VisitorContentConsentState? state,
    required int? epoch,
  }) {
    if (state == null || epoch == null || epoch < 1) {
      return null;
    }
    return OneSayVisitorConsentSnapshot(state: state, epoch: epoch);
  }

  /// Parses a valid `(state, epoch)` pair from LiveKit participant attributes.
  static OneSayVisitorConsentSnapshot? parseAttributes(Map<String, String> attributes) {
    final String? rawState = attributes[OneSayConsentAttributes.contentDeliveryKey];
    final String? rawEpoch = attributes[OneSayConsentAttributes.epochKey];
    if (rawState == null || rawEpoch == null) {
      return null;
    }
    final VisitorContentConsentState state;
    try {
      state = VisitorContentConsentState.fromWireValue(rawState);
    } on FormatException {
      return null;
    }
    final int? epoch = _parsePositiveEpoch(rawEpoch);
    if (epoch == null) {
      return null;
    }
    return OneSayVisitorConsentSnapshot(state: state, epoch: epoch);
  }

  /// Parses consent attributes from a participant JWT's `attributes` claim without
  /// inspecting or validating any wall-clock expiry claim.
  static OneSayVisitorConsentSnapshot? parseFromJwtClaims(String token) {
    final List<String> segments = token.split('.');
    if (segments.length != 3 || segments[1].isEmpty) {
      return null;
    }
    try {
      final String normalized = base64Url.normalize(segments[1]);
      final Object? decoded = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (decoded is! Map<String, Object?>) return null;
      final Object? rawAttrs = decoded['attributes'];
      if (rawAttrs is! Map<Object?, Object?>) return null;
      final Map<String, String> attrs = <String, String>{};
      for (final MapEntry<Object?, Object?> entry in rawAttrs.entries) {
        final Object? key = entry.key;
        final Object? val = entry.value;
        if (key is String && val is String) {
          attrs[key] = val;
        }
      }
      return parseAttributes(attrs);
    } on Object {
      return null;
    }
  }

  static int? _parsePositiveEpoch(String raw) {
    if (raw.isEmpty || raw.length > 18) return null;
    final int first = raw.codeUnitAt(0);
    if (first < 0x31 || first > 0x39) return null;
    for (int i = 1; i < raw.length; i++) {
      final int c = raw.codeUnitAt(i);
      if (c < 0x30 || c > 0x39) return null;
    }
    final int? parsed = int.tryParse(raw);
    if (parsed == null || parsed < 1) return null;
    return parsed;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OneSayVisitorConsentSnapshot &&
          other.state == state &&
          other.epoch == epoch);

  @override
  int get hashCode => Object.hash(state, epoch);

  @override
  String toString() => 'OneSayVisitorConsentSnapshot(state: ${state.wireValue}, epoch: $epoch)';
}

/// Pure, deterministic monotonic `(state, epoch)` consent reducer.
/// Never regresses to a lower epoch and allows same-epoch transition strictly toward `withdrawn`.
final class OneSayConsentReducer {
  OneSayConsentReducer({OneSayVisitorConsentSnapshot? initial})
      : _current = (initial != null && initial.epoch >= 1) ? initial : null;

  OneSayVisitorConsentSnapshot? _current;

  OneSayVisitorConsentSnapshot? get current => _current;

  bool get hasAuthoritativeState => _current != null;

  /// Effective state for UI rendering (`denied` before any authoritative server snapshot arrives).
  VisitorContentConsentState get effectiveState =>
      _current?.state ?? VisitorContentConsentState.denied;

  int get effectiveEpoch => _current?.epoch ?? 0;

  /// Attempts to advance state with an incoming snapshot.
  /// Returns `true` if accepted as newer/authoritative, or `false` if ignored as stale/duplicate.
  bool apply(OneSayVisitorConsentSnapshot incoming) {
    if (incoming.epoch < 1) {
      return false;
    }
    final OneSayVisitorConsentSnapshot? existing = _current;
    if (existing == null) {
      _current = incoming;
      return true;
    }
    if (incoming.epoch > existing.epoch) {
      _current = incoming;
      return true;
    }
    if (incoming.epoch < existing.epoch) {
      return false;
    }
    // Same epoch: transition strictly toward `withdrawn` from a non-withdrawn state.
    if (incoming.state == VisitorContentConsentState.withdrawn &&
        existing.state != VisitorContentConsentState.withdrawn) {
      _current = incoming;
      return true;
    }
    return false;
  }

  void reset() {
    _current = null;
  }
}

/// Monotonic `(state, epoch)` visitor consent state machine with broadcast [Stream] observation
/// across HTTP admission/consent responses, JWT claims, and LiveKit participant attributes.
final class OneSayConsentStateMachine {
  OneSayConsentStateMachine({OneSayVisitorConsentSnapshot? initial})
      : _reducer = OneSayConsentReducer(initial: initial);

  final OneSayConsentReducer _reducer;
  final StreamController<OneSayVisitorConsentSnapshot> _controller =
      StreamController<OneSayVisitorConsentSnapshot>.broadcast();
  bool _disposed = false;

  /// Returns `true` only when both identities are non-empty and match exactly,
  /// preventing empty-string / null identity collisions across participants.
  static bool isLocalParticipantIdentityMatch({
    required String? participantIdentity,
    required String? localIdentity,
  }) {
    if (participantIdentity == null || localIdentity == null) {
      return false;
    }
    final String p = participantIdentity.trim();
    final String l = localIdentity.trim();
    if (p.isEmpty || l.isEmpty) {
      return false;
    }
    return p == l;
  }

  OneSayVisitorConsentSnapshot? get currentSnapshot => _reducer.current;

  bool get hasAuthoritativeState => _reducer.hasAuthoritativeState;

  VisitorContentConsentState get effectiveState => _reducer.effectiveState;

  int get effectiveEpoch => _reducer.effectiveEpoch;

  /// Broadcast stream emitting every monotonic consent state/epoch advance.
  Stream<OneSayVisitorConsentSnapshot> get updates => _controller.stream;

  /// Applies an authoritative snapshot and broadcasts if the state or epoch advanced.
  bool apply(OneSayVisitorConsentSnapshot incoming) {
    if (_disposed) return false;
    final bool changed = _reducer.apply(incoming);
    final OneSayVisitorConsentSnapshot? latest = _reducer.current;
    if (changed && latest != null && !_controller.isClosed) {
      _controller.add(latest);
    }
    return changed;
  }

  /// Parses and applies LiveKit participant attributes (`onesay.consent.content_delivery`, `onesay.consent.epoch`).
  bool applyAttributes(Map<String, String> attributes) {
    final OneSayVisitorConsentSnapshot? snapshot =
        OneSayVisitorConsentSnapshot.parseAttributes(attributes);
    if (snapshot == null) return false;
    return apply(snapshot);
  }

  /// Applies a [VisitorContentConsentResource] returned by Control grant/withdraw endpoints.
  bool applyResource(VisitorContentConsentResource resource) {
    final OneSayVisitorConsentSnapshot? snapshot = OneSayVisitorConsentSnapshot.parse(
      state: resource.state,
      epoch: resource.consentEpoch,
    );
    if (snapshot == null) return false;
    return apply(snapshot);
  }

  /// Parses and applies consent attributes from a participant JWT's `attributes` claim.
  bool applyJwt(String token) {
    final OneSayVisitorConsentSnapshot? snapshot =
        OneSayVisitorConsentSnapshot.parseFromJwtClaims(token);
    if (snapshot == null) return false;
    return apply(snapshot);
  }

  /// Resets the monotonic reducer (for starting a fresh call).
  void reset() {
    _reducer.reset();
  }

  /// Closes the broadcast stream cleanly.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _controller.close();
  }
}
