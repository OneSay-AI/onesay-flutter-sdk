import 'dart:typed_data';

import 'package:livekit_client/livekit_client.dart';
import 'package:onesay_core/onesay_core.dart';

/// Optional hook invoked when [OneSayE2eeKeyPoller] activates a new local sender epoch index.
typedef OneSaySenderKeyIndexActivator = Future<void> Function(
  int keyIndex,
  String participantIdentity,
);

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
    await keyProvider.setRawKey(
      keyData,
      participantId: participantIdentity,
      keyIndex: keyIndex,
    );
  }

  @override
  Future<void> activateSenderKeyIndex({
    required int keyIndex,
    required String participantIdentity,
  }) async {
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
  }
}

/// Opt-in E2EE key provider bridging [OneSayE2eeKeyPoller] directly into unmodified
/// upstream `livekit_client` [BaseKeyProvider] and [E2EEOptions]
/// (`sharedKey: false`, `ratchetWindowSize: 0`, `keyRingSize: 16`).
///
/// Pass [e2eeOptions] into stock `RoomOptions(encryption: provider.e2eeOptions)`,
/// call [attachRoom] with the stock `Room` so sender epoch rotations update
/// `room.e2eeManager?.setKeyIndex(...)` automatically (unless overridden via
/// `onActivateSenderKeyIndex`), and then call [start]. Transient media-key polling
/// errors retain existing installed keys and never drop the active call.
final class OneSayE2eeKeyProvider {
  OneSayE2eeKeyProvider._({
    required this.liveKitKeyProvider,
    required _LiveKitBaseKeyProviderSink sink,
    required this.poller,
  }) : _sink = sink;

  factory OneSayE2eeKeyProvider.withKeyProvider({
    required BaseKeyProvider liveKitKeyProvider,
    required OneSayControlClient control,
    required String connectionId,
    required int connectionGeneration,
    Duration pollInterval = OneSayE2eeKeyPoller.defaultPollInterval,
    void Function(OneSayE2eeKeyPollErrorEvent event)? onError,
    OneSaySenderKeyIndexActivator? onActivateSenderKeyIndex,
  }) {
    final _LiveKitBaseKeyProviderSink sink = _LiveKitBaseKeyProviderSink(
      keyProvider: liveKitKeyProvider,
      onActivateSenderKeyIndex: onActivateSenderKeyIndex,
    );
    final OneSayE2eeKeyPoller poller = OneSayE2eeKeyPoller.withControlClient(
      control: control,
      connectionId: connectionId,
      connectionGeneration: connectionGeneration,
      sink: sink,
      pollInterval: pollInterval,
      onError: onError,
    );
    return OneSayE2eeKeyProvider._(
      liveKitKeyProvider: liveKitKeyProvider,
      sink: sink,
      poller: poller,
    );
  }

  /// Creates an upstream [BaseKeyProvider] configured for per-participant OneSay E2EE
  /// (`sharedKey: false`, `ratchetWindowSize: 0`, `keyRingSize: 16`) and wires it to
  /// [OneSayE2eeKeyPoller].
  static Future<OneSayE2eeKeyProvider> create({
    required OneSayControlClient control,
    required String connectionId,
    required int connectionGeneration,
    Duration pollInterval = OneSayE2eeKeyPoller.defaultPollInterval,
    void Function(OneSayE2eeKeyPollErrorEvent event)? onError,
    OneSaySenderKeyIndexActivator? onActivateSenderKeyIndex,
  }) async {
    final BaseKeyProvider keyProvider = await BaseKeyProvider.create(
      sharedKey: false,
      ratchetWindowSize: 0,
      keyRingSize: OneSayE2eeKeyPoller.keyringSize,
    );
    return OneSayE2eeKeyProvider.withKeyProvider(
      liveKitKeyProvider: keyProvider,
      control: control,
      connectionId: connectionId,
      connectionGeneration: connectionGeneration,
      pollInterval: pollInterval,
      onError: onError,
      onActivateSenderKeyIndex: onActivateSenderKeyIndex,
    );
  }

  final BaseKeyProvider liveKitKeyProvider;
  final OneSayE2eeKeyPoller poller;
  final _LiveKitBaseKeyProviderSink _sink;

  /// Upstream `livekit_client` [E2EEOptions] for `RoomOptions(encryption: provider.e2eeOptions)`.
  E2EEOptions get e2eeOptions => E2EEOptions(keyProvider: liveKitKeyProvider);

  /// Binds the stock LiveKit [Room] so sender epoch activations invoke
  /// `room.e2eeManager?.setKeyIndex(keyIndex, participantIdentity: participantIdentity)`
  /// by default whenever `onActivateSenderKeyIndex` is not explicitly supplied.
  void attachRoom(Room room) {
    _sink.attachedRoom = room;
  }

  /// Detaches any previously attached [Room] reference without disconnecting the room.
  void detachRoom() {
    _sink.attachedRoom = null;
  }

  /// Starts the 15-second media key polling loop.
  void start({bool immediateRefresh = true}) =>
      poller.start(immediateRefresh: immediateRefresh);

  /// Stops the media key polling loop cleanly after Room disconnect and detaches [Room].
  void stop() {
    poller.stop();
    _sink.attachedRoom = null;
  }
}
