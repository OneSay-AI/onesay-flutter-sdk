import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart';
import 'package:onesay_core/onesay_core.dart';

/// Optional hook replacing the default sender activation
/// (`room.e2eeManager?.setKeyIndex(keyIndex, participantIdentity: participantIdentity)`).
typedef OneSaySenderKeyIndexActivator = Future<void> Function(
  int keyIndex,
  String participantIdentity,
);

/// Constant-length byte list comparison for validating caller-supplied [rtc.KeyProviderOptions].
bool _bytesEqual(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  for (int i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}

/// Error for a key install or sender activation that upstream LiveKit refused. The message is
/// fixed and never carries key bytes or the upstream error text.
OneSayError _keyInstallError(String message) {
  return OneSayError(
    code: OneSayErrorCode.resourceStateInvalid,
    rawCode: OneSayErrorCode.resourceStateInvalid.wireCode,
    message: message,
    type: 'sdk.rtc_encryption',
    isRetryable: false,
  );
}

final class _LiveKitBaseKeyProviderSink implements OneSayMediaKeySink {
  _LiveKitBaseKeyProviderSink({
    required this.keyProvider,
    this.onActivateSenderKeyIndex,
  });

  final BaseKeyProvider keyProvider;
  final OneSaySenderKeyIndexActivator? onActivateSenderKeyIndex;
  Room? attachedRoom;

  @override
  Future<void> installMediaKey({
    required Uint8List keyData,
    required String participantIdentity,
    required int keyIndex,
  }) async {
    try {
      // Upstream BaseKeyProvider copies the raw key and records it as the latest index for
      // participantIdentity (getLatestIndex), which E2EEManager gives every frame cryptor it
      // creates later for that participant.
      await keyProvider.setRawKey(
        keyData,
        participantId: participantIdentity,
        keyIndex: keyIndex,
      );
    } on OneSayError {
      rethrow;
    } on Object {
      throw _keyInstallError('RTC media key could not be installed.');
    } finally {
      OneSayCrypto.zeroizeBytes(keyData);
    }
  }

  @override
  Future<void> activateSenderKeyIndex({
    required int keyIndex,
    required String participantIdentity,
  }) async {
    try {
      final OneSaySenderKeyIndexActivator? activator = onActivateSenderKeyIndex;
      if (activator != null) {
        await activator(keyIndex, participantIdentity);
        return;
      }
      final Room? room = attachedRoom;
      if (room != null) {
        await room.e2eeManager?.setKeyIndex(
          keyIndex,
          participantIdentity: participantIdentity,
        );
      }
    } on OneSayError {
      rethrow;
    } on Object {
      throw _keyInstallError('RTC media key index could not be activated.');
    }
  }
}

/// Opt-in E2EE media keys bridging [OneSayMediaKeyController] into unmodified upstream
/// `livekit_client` [BaseKeyProvider] and [E2EEOptions]
/// (`sharedKey: false`, `ratchetWindowSize: 0`, `keyRingSize: 16`, HKDF key derivation).
///
/// Frame keys are derived from each 32-byte media key with HKDF and LiveKit's default ratchet
/// salt, the same frame keys as the JavaScript SDK (`livekit-client` imports raw keys with HKDF).
///
/// Pass [e2eeOptions] into stock `RoomOptions(e2eeOptions: provider.e2eeOptions)`, call
/// [attachRoom] with the stock `Room`, then `await` [refresh] before `room.connect(...)`: a
/// failed join-time read throws, so the join fails closed. `RoomOptions.e2eeOptions` encrypts
/// media only, like the JavaScript SDK; upstream's newer `RoomOptions.encryption` also encrypts
/// data packets, which not every OneSay participant can read. After that, keys are read again only
/// when the Room's own events ask for it: a server-origin `onesay.e2ee.rotate` data packet, a
/// track E2EE failure, a track from a publisher without a key, or a reconnect. There is no
/// polling. A failed background read keeps the installed keys, never disconnects the Room and is
/// reported once through `onFailed`.
///
/// Sender activation calls `room.e2eeManager?.setKeyIndex(...)` on the attached Room (unless
/// `onActivateSenderKeyIndex` is supplied). A local track published later takes
/// `BaseKeyProvider.getLatestIndex(localIdentity)`, which is the active sender index because the
/// sender key is always installed last.
final class OneSayE2eeKeyProvider {
  OneSayE2eeKeyProvider._({
    required this.liveKitKeyProvider,
    required _LiveKitBaseKeyProviderSink sink,
    required this.controller,
  }) : _sink = sink;

  /// Wires a caller-supplied upstream [BaseKeyProvider] to [OneSayMediaKeyController].
  ///
  /// Fails closed with a non-retryable `sdk.rtc_encryption` [OneSayError] unless
  /// [liveKitKeyProvider] derives frame keys with HKDF
  /// (`rtc.KeyProviderOptions(keyDerivationAlgorithm: rtc.KeyDerivationAlgorithm.kHKDF)` from
  /// `package:flutter_webrtc`), disables shared keys (`sharedKey: false`), keeps LiveKit's default
  /// ratchet salt (`defaultRatchetSalt`), and configures `keyRingSize >= 16` (`ratchetWindowSize: 0`
  /// is also recommended, as [create] sets).
  factory OneSayE2eeKeyProvider.withKeyProvider({
    required BaseKeyProvider liveKitKeyProvider,
    required OneSayControlClient control,
    required String connectionId,
    required String roomId,
    required int connectionGeneration,
    void Function(OneSayError error)? onFailed,
    OneSaySenderKeyIndexActivator? onActivateSenderKeyIndex,
  }) {
    final rtc.KeyProviderOptions options = liveKitKeyProvider.options;
    if (options.keyDerivationAlgorithm != rtc.KeyDerivationAlgorithm.kHKDF) {
      throw _keyInstallError(
        'BaseKeyProvider must use KeyDerivationAlgorithm.kHKDF for OneSay E2EE.',
      );
    }
    if (options.sharedKey) {
      throw _keyInstallError(
        'BaseKeyProvider must disable sharedKey for OneSay E2EE.',
      );
    }
    if (options.keyRingSize < OneSayMediaKeyController.ringSize) {
      throw _keyInstallError(
        'BaseKeyProvider keyRingSize must be at least ${OneSayMediaKeyController.ringSize} for OneSay E2EE.',
      );
    }
    if (!_bytesEqual(options.ratchetSalt, defaultRatchetSalt.codeUnits)) {
      throw _keyInstallError(
        'BaseKeyProvider must keep LiveKit default ratchetSalt for OneSay E2EE.',
      );
    }
    final _LiveKitBaseKeyProviderSink sink = _LiveKitBaseKeyProviderSink(
      keyProvider: liveKitKeyProvider,
      onActivateSenderKeyIndex: onActivateSenderKeyIndex,
    );
    final OneSayMediaKeyController controller = OneSayMediaKeyController.withControlClient(
      control: control,
      connectionId: connectionId,
      roomId: roomId,
      connectionGeneration: connectionGeneration,
      sink: sink,
      localIdentity: () => sink.attachedRoom?.localParticipant?.identity,
      onFailed: onFailed,
    );
    return OneSayE2eeKeyProvider._(
      liveKitKeyProvider: liveKitKeyProvider,
      sink: sink,
      controller: controller,
    );
  }

  /// Creates an upstream [BaseKeyProvider] configured for per-participant OneSay E2EE
  /// (`sharedKey: false`, `ratchetWindowSize: 0`, `keyRingSize: 16`, HKDF key derivation) and
  /// wires it to [OneSayMediaKeyController].
  ///
  /// HKDF gives the same frame keys as the JavaScript SDK. Upstream `BaseKeyProvider.create` has
  /// no key-derivation parameter, so this builds the provider the way `BaseKeyProvider.create`
  /// does (upstream default ratchet salt, magic bytes, failure tolerance and discard flag),
  /// selects `rtc.KeyDerivationAlgorithm.kHKDF` in flutter_webrtc's `KeyProviderOptions`, and
  /// wraps the result with upstream's public `BaseKeyProvider(keyProvider, options)` constructor.
  static Future<OneSayE2eeKeyProvider> create({
    required OneSayControlClient control,
    required String connectionId,
    required String roomId,
    required int connectionGeneration,
    void Function(OneSayError error)? onFailed,
    OneSaySenderKeyIndexActivator? onActivateSenderKeyIndex,
  }) async {
    final rtc.KeyProviderOptions options = rtc.KeyProviderOptions(
      sharedKey: false,
      ratchetSalt: Uint8List.fromList(defaultRatchetSalt.codeUnits),
      ratchetWindowSize: 0,
      uncryptedMagicBytes: Uint8List.fromList(defaultMagicBytes.codeUnits),
      failureTolerance: defaultFailureTolerance,
      keyRingSize: OneSayMediaKeyController.ringSize,
      discardFrameWhenCryptorNotReady: defaultDiscardFrameWhenCryptorNotReady,
      keyDerivationAlgorithm: rtc.KeyDerivationAlgorithm.kHKDF,
    );
    final rtc.KeyProvider rtcKeyProvider =
        await rtc.frameCryptorFactory.createDefaultKeyProvider(options);
    return OneSayE2eeKeyProvider.withKeyProvider(
      liveKitKeyProvider: BaseKeyProvider(rtcKeyProvider, options),
      control: control,
      connectionId: connectionId,
      roomId: roomId,
      connectionGeneration: connectionGeneration,
      onFailed: onFailed,
      onActivateSenderKeyIndex: onActivateSenderKeyIndex,
    );
  }

  /// E2EE failure states of upstream [TrackE2EEStateEvent] that start a bounded self-heal.
  static const Set<E2EEState> _failureStates = <E2EEState>{
    E2EEState.kMissingKey,
    E2EEState.kEncryptionFailed,
    E2EEState.kDecryptionFailed,
    E2EEState.kInternalError,
  };

  final BaseKeyProvider liveKitKeyProvider;
  final OneSayMediaKeyController controller;
  final _LiveKitBaseKeyProviderSink _sink;
  EventsListener<RoomEvent>? _listener;

  /// Upstream `livekit_client` [E2EEOptions] for `RoomOptions(e2eeOptions: provider.e2eeOptions)`
  /// (media-only encryption, like the JavaScript SDK).
  E2EEOptions get e2eeOptions => E2EEOptions(keyProvider: liveKitKeyProvider);

  /// Binds the stock LiveKit [Room] through its own `EventsListener<RoomEvent>`:
  /// `DataReceivedEvent` (server origin, topic `onesay.e2ee.rotate`) -> rotation notice,
  /// `TrackE2EEStateEvent` failure -> self-heal, `TrackSubscribedEvent` -> self-heal for a
  /// publisher without a key, `RoomReconnectedEvent` -> read again, `RoomDisconnectedEvent` ->
  /// stop. Sender activation uses `room.e2eeManager?.setKeyIndex(...)` on this Room.
  void attachRoom(Room room) {
    final EventsListener<RoomEvent>? previous = _listener;
    _listener = null;
    if (previous != null) unawaited(previous.dispose());
    _sink.attachedRoom = room;
    final EventsListener<RoomEvent> listener = room.createListener();
    listener
      ..on<DataReceivedEvent>((DataReceivedEvent event) {
        // `DataReceivedEvent` does not expose the packet kind, so reliability cannot be checked here.
        if (OneSayMediaKeyController.isServerRotationNotice(
          participantPresent: event.participant != null,
          reliable: null,
          topic: event.topic,
          payload: event.data,
        )) {
          controller.onRotationNotice(Uint8List.fromList(event.data));
        }
      })
      ..on<TrackE2EEStateEvent>((TrackE2EEStateEvent event) {
        if (_failureStates.contains(event.state)) {
          controller.onEncryptionError(event.participant.identity);
        }
      })
      ..on<TrackSubscribedEvent>((TrackSubscribedEvent event) {
        final String identity = event.participant.identity;
        if (identity.isNotEmpty && identical(room.remoteParticipants[identity], event.participant)) {
          controller.onTrackSubscribed(identity);
        }
      })
      ..on<RoomReconnectedEvent>((_) {
        controller.onReconnected();
      })
      ..on<RoomDisconnectedEvent>((_) {
        controller.dispose();
      });
    _listener = listener;
  }

  /// Removes the Room listener and the Room reference without disconnecting the Room.
  Future<void> detachRoom() async {
    final EventsListener<RoomEvent>? existing = _listener;
    _listener = null;
    _sink.attachedRoom = null;
    if (existing != null) {
      await existing.dispose();
    }
  }

  /// Reads and installs the media keys (call and `await` it before `room.connect(...)`).
  /// Throws when the keys cannot be installed, so the join fails closed.
  Future<void> refresh() => controller.refresh();

  /// Stops media key handling and detaches the Room; call it after the Room disconnects.
  Future<void> stop() async {
    controller.dispose();
    await detachRoom();
  }
}
