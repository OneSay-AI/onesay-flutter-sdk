import 'package:livekit_client/livekit_client.dart';
import 'package:onesay_core/onesay_core.dart';

import 'onesay_token_source.dart';

/// Non-intrusive `livekit_client` [EventsListener<RoomEvent>] observer that reconciles
/// visitor content delivery consent state across pre-join admission snapshots and live
/// participant attribute updates (`onesay.consent.content_delivery`, `onesay.consent.epoch`)
/// using [OneSayConsentStateMachine].
///
/// Never disconnects the room, never hides upstream `Room`, and never tears down
/// subscriptions or listeners during `RoomReconnectingEvent` / `RoomSignalReconnectingEvent`.
final class OneSayConsentObserver {
  OneSayConsentObserver({
    OneSayConsentStateMachine? stateMachine,
    OneSayTokenSourceCore? tokenSourceCore,
  })  : stateMachine = stateMachine ?? OneSayConsentStateMachine(),
        _tokenSourceCore = tokenSourceCore;

  factory OneSayConsentObserver.fromTokenSource({
    OneSayConsentStateMachine? stateMachine,
    required OneSayTokenSource tokenSource,
  }) {
    return OneSayConsentObserver(
      stateMachine: stateMachine,
      tokenSourceCore: tokenSource.core,
    );
  }

  final OneSayConsentStateMachine stateMachine;
  final OneSayTokenSourceCore? _tokenSourceCore;

  EventsListener<RoomEvent>? _listener;
  Room? _observedRoom;

  /// Attaches this observer non-intrusively to a stock `livekit_client` [Room].
  Future<void> attach(Room room) async {
    await detach();
    _observedRoom = room;
    final EventsListener<RoomEvent> listener = room.createListener();
    listener
      ..on<RoomConnectedEvent>((_) {
        _syncFromRoomAndAdmission(room);
      })
      ..on<RoomReconnectedEvent>((_) {
        _syncFromRoomAndAdmission(room);
      })
      ..on<ParticipantAttributesChanged>((ParticipantAttributesChanged event) {
        _handleParticipantAttributesChanged(room, event);
      });
    _listener = listener;
    _syncFromRoomAndAdmission(room);
  }

  /// Detaches this observer from the stock [Room] without disconnecting the room.
  Future<void> detach() async {
    final EventsListener<RoomEvent>? existing = _listener;
    _listener = null;
    _observedRoom = null;
    if (existing != null) {
      await existing.dispose();
    }
  }

  /// Whether this observer is currently attached to a stock [Room].
  bool get isAttached => _listener != null && _observedRoom != null;

  void _handleParticipantAttributesChanged(
    Room room,
    ParticipantAttributesChanged event,
  ) {
    final LocalParticipant? local = room.localParticipant;
    if (local == null) return;

    final bool isLocal = identical(event.participant, local) ||
        OneSayConsentStateMachine.isLocalParticipantIdentityMatch(
          participantIdentity: event.participant.identity,
          localIdentity: local.identity,
        );
    if (!isLocal) return;

    // Upstream LiveKit passes only changed keys in `event.attributes` (diff).
    // Merge full `participant.attributes` with the diff before parsing `(state, epoch)`.
    final Map<String, String> merged = <String, String>{
      ...event.participant.attributes,
      ...event.attributes,
    };
    stateMachine.applyAttributes(merged);
  }

  void _syncFromRoomAndAdmission(Room room) {
    final OneSayVisitorConsentSnapshot? admissionConsent =
        _tokenSourceCore?.lastAdmission?.consent;
    if (admissionConsent != null) {
      stateMachine.apply(admissionConsent);
    }
    final LocalParticipant? local = room.localParticipant;
    if (local != null && local.attributes.isNotEmpty) {
      stateMachine.applyAttributes(local.attributes);
    }
  }
}
