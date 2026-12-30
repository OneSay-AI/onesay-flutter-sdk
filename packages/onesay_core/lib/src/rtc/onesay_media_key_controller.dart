import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../control/generated/generated_models.dart';
import '../control/generated/generated_spec.dart';
import '../control/onesay_control_client.dart';
import '../control/onesay_error.dart';
import '../crypto/onesay_crypto.dart';

/// Sink that installs per-participant 32-byte E2EE media keys into the LiveKit key provider
/// and points the local sender's LiveKit frame cryptors at the active key index.
abstract interface class OneSayMediaKeySink {
  /// Installs [keyData] for [participantIdentity] in ring slot [keyIndex].
  ///
  /// [keyData] is an independent 32-byte copy owned by the sink.
  Future<void> installMediaKey({
    required Uint8List keyData,
    required String participantIdentity,
    required int keyIndex,
  });

  /// Points the local sender's frame cryptors at ring slot [keyIndex].
  Future<void> activateSenderKeyIndex({
    required int keyIndex,
    required String participantIdentity,
  });
}

/// Cancels a pending one-shot timer started by [OneSayMediaKeyOneShotTimer].
typedef OneSayMediaKeyTimerCancel = void Function();

/// Starts ONE one-shot timer that calls [callback] once, asynchronously, after [duration]
/// and returns a function that cancels it. The default uses a one-shot `dart:async` timer.
typedef OneSayMediaKeyOneShotTimer = OneSayMediaKeyTimerCancel Function(
  Duration duration,
  void Function() callback,
);

enum _MediaKeyTrigger { notice, reconnected, selfHeal, retry }

final class _PlannedMediaKey {
  _PlannedMediaKey({
    required this.identity,
    required this.legacy,
    required this.generation,
    required this.keyIndex,
    required this.material,
  });

  final String identity;

  /// `false`: [generation] is a `key_generation`; `true`: [generation] is a legacy epoch.
  final bool legacy;
  final int generation;
  final int keyIndex;
  final Uint8List material;
}

final class _RotationNotice {
  const _RotationNotice(this.publisherIdentity, this.keyGeneration);

  final String publisherIdentity;
  final int keyGeneration;
}

/// Selected-mode E2EE media keys for one RTC connection.
///
/// Keys are read once at join ([refresh], before the LiveKit connect) and read again only on a
/// server-origin rotation notice (topic [rotationTopic], delivered by the LiveKit server with no
/// sender participant), a Room reconnect, or bounded self-healing after an encryption error or a
/// track from an unknown publisher. There is no periodic timer and no client-clock check: the
/// only timer is one bounded one-shot backoff after a failed background read.
///
/// Receiver keys are installed before the local sender key, the sender key is installed last
/// and then activated, so the LiveKit key provider's latest index for the local identity is
/// always the active sender slot. A failed background read keeps every installed key and never
/// disconnects the Room; access removal is enforced by the server.
final class OneSayMediaKeyController {
  OneSayMediaKeyController({
    required this.connectionId,
    required this.roomId,
    required this.connectionGeneration,
    required Future<RTCMediaKeysResource> Function() read,
    required this.sink,
    String? Function()? localIdentity,
    this.onFailed,
    OneSayMediaKeyOneShotTimer? oneShotTimer,
  })  : _read = read,
        _localIdentity = localIdentity,
        _oneShotTimer = oneShotTimer ?? _defaultOneShotTimer;

  /// Convenience constructor reading keys with [OneSayControlClient.getRtcMediaKeys].
  factory OneSayMediaKeyController.withControlClient({
    required OneSayControlClient control,
    required String connectionId,
    required String roomId,
    required int connectionGeneration,
    required OneSayMediaKeySink sink,
    String? Function()? localIdentity,
    void Function(OneSayError error)? onFailed,
    OneSayMediaKeyOneShotTimer? oneShotTimer,
  }) {
    return OneSayMediaKeyController(
      connectionId: connectionId,
      roomId: roomId,
      connectionGeneration: connectionGeneration,
      read: () async => (await control.getRtcMediaKeys(
        connectionId,
        timeout: const Duration(seconds: 10),
      ))
          .value,
      sink: sink,
      localIdentity: localIdentity,
      onFailed: onFailed,
      oneShotTimer: oneShotTimer,
    );
  }

  /// LiveKit key ring size; a key's index is its generation (or legacy epoch) modulo 16.
  static const int ringSize = 16;

  /// Topic of the server-origin rotation notice sent over LiveKit data.
  static const String rotationTopic = 'onesay.e2ee.rotate';

  /// One-shot backoff delays after a failed background read.
  static const List<Duration> backoffDelays = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 16),
    Duration(seconds: 30),
  ];

  /// Retries after which a background failure is reported through [onFailed].
  static const int maxBackoffRetries = 5;

  /// Largest receiver list accepted in one response.
  static const int maxReceivers = 64;

  /// Largest rotation notice payload accepted, in bytes.
  static const int maxRotationNoticeBytes = 512;

  /// Decoded media key length in bytes.
  static const int mediaKeyByteLength = 32;

  /// Largest accepted key generation (2^53 - 1).
  static const int maxKeyGeneration = 9007199254740991;

  static const int _legacyEpochMs = 30000;
  static final RegExp _identityPattern = RegExp(r'^[a-f0-9]{32}$');
  static final RegExp _base64KeyPattern = RegExp(r'^[A-Za-z0-9+/]{43}=$');
  static final RegExp _rfc3339Pattern = RegExp(
    r'^\d{4}-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12]\d|3[01])T(?:[01]\d|2[0-3]):[0-5]\d:(?:[0-5]\d|60)'
    r'(?:\.\d+)?(?:Z|z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$',
  );
  static const Set<String> _validNoticeReasons = <String>{
    'member_revoked',
    'permission_downgraded',
    'publisher_joined',
  };

  /// Whether a LiveKit data packet is a server-origin rotation notice.
  ///
  /// Accepts only a packet with no sender participant (the LiveKit server delivers
  /// `RoomService.SendData` without one; every peer `publishData` carries one), on topic
  /// [rotationTopic], with a payload of 1 to [maxRotationNoticeBytes] bytes. A packet whose kind is
  /// known to be lossy ([reliable] `false`) is rejected; pass `null` when the LiveKit SDK does not
  /// expose the packet kind.
  static bool isServerRotationNotice({
    required bool participantPresent,
    required bool? reliable,
    required String? topic,
    required List<int> payload,
  }) {
    return !participantPresent &&
        reliable != false &&
        topic == rotationTopic &&
        payload.isNotEmpty &&
        payload.length <= maxRotationNoticeBytes;
  }

  final String connectionId;
  final String roomId;
  final int connectionGeneration;
  final OneSayMediaKeySink sink;

  /// Called once per failure episode on a non-retryable error or after the backoff is exhausted.
  /// Installed keys stay and the Room is never disconnected.
  final void Function(OneSayError error)? onFailed;

  final Future<RTCMediaKeysResource> Function() _read;
  final String? Function()? _localIdentity;
  final OneSayMediaKeyOneShotTimer _oneShotTimer;

  final Map<String, int> _installedGenerations = <String, int>{};
  final Map<String, Set<int>> _installedLegacyEpochs = <String, Set<int>>{};
  final Set<String> _knownPeers = <String>{};
  final Map<String, int> _pendingNoticeTargets = <String, int>{};
  Future<bool>? _inflight;
  OneSayMediaKeyTimerCancel? _cancelRetry;
  bool _pendingGeneralRefresh = false;
  bool _observedResponse = false;
  bool _hasLocalSender = false;
  bool _disposed = false;
  bool _reported = false;
  int _consecutiveFailures = 0;
  int _noProgressRetries = 0;
  int? _activeSenderKeyIndex;

  /// Key index last activated for the local sender, or `null` before the first sender install.
  int? get activeSenderKeyIndex => _activeSenderKeyIndex;

  /// Whether [dispose] was called.
  bool get isDisposed => _disposed;

  /// Reads the keys once and installs them (single flight: concurrent callers share one read).
  ///
  /// Call it before the LiveKit connect; a failure throws (`sdk.rtc_encryption` or the Control
  /// error) so the join fails closed.
  Future<void> refresh() async {
    final bool progressed = await _runSingleFlight();
    if (_disposed) return;
    _consecutiveFailures = 0;
    if (progressed) {
      _noProgressRetries = 0;
      _reported = false;
      _cancelRetryTimer();
    }
    if (_hasPendingWork()) {
      _clearPendingWork();
      _triggerBackground(_MediaKeyTrigger.notice);
    }
  }

  /// Handles the payload of a LiveKit data packet accepted by [isServerRotationNotice].
  /// Anything malformed, stale or for another room is ignored without a read.
  void onRotationNotice(Uint8List payload) {
    if (_disposed) return;
    final _RotationNotice? notice = _parseRotationNotice(payload, roomId);
    if (notice == null) return;
    if (_observedResponse && !_hasLocalSender && _localIdentity?.call() == notice.publisherIdentity) {
      return;
    }
    final int? installed = _installedGenerations[notice.publisherIdentity];
    if (installed != null && installed >= notice.keyGeneration) return;
    // A server-origin notice with a strictly newer generation resets the failure and self-heal budgets.
    _consecutiveFailures = 0;
    _noProgressRetries = 0;
    _reported = false;
    _cancelRetryTimer();
    _triggerBackground(
      _MediaKeyTrigger.notice,
      noticeIdentity: notice.publisherIdentity,
      noticeGeneration: notice.keyGeneration,
    );
  }

  /// Handles a LiveKit encryption or decryption failure (bounded self-heal).
  void onEncryptionError([String? participantIdentity]) {
    _scheduleSelfHeal();
  }

  /// Handles a LiveKit track subscription; a publisher without an installed key starts a bounded self-heal.
  void onTrackSubscribed(String publisherIdentity) {
    if (_disposed || !_identityPattern.hasMatch(publisherIdentity)) return;
    if (_knownPeers.contains(publisherIdentity)) return;
    _scheduleSelfHeal();
  }

  /// Handles a LiveKit Room reconnect: reads the keys again.
  void onReconnected() {
    if (_disposed) return;
    _consecutiveFailures = 0;
    _noProgressRetries = 0;
    _reported = false;
    _cancelRetryTimer();
    _triggerBackground(_MediaKeyTrigger.reconnected);
  }

  /// Stops all work; installed LiveKit keys are left to the Room teardown.
  void dispose() {
    _disposed = true;
    _clearPendingWork();
    _cancelRetryTimer();
    _installedGenerations.clear();
    _installedLegacyEpochs.clear();
    _knownPeers.clear();
  }

  OneSayError _unavailable(String message) {
    return OneSayError(
      code: OneSayErrorCode.resourceStateInvalid,
      rawCode: OneSayErrorCode.resourceStateInvalid.wireCode,
      message: message,
      type: 'sdk.rtc_encryption',
      isRetryable: false,
    );
  }

  OneSayError _invalid() => _unavailable('RTC media key response is invalid.');

  void _cancelRetryTimer() {
    final OneSayMediaKeyTimerCancel? cancel = _cancelRetry;
    _cancelRetry = null;
    if (cancel != null) cancel();
  }

  void _reportFailure(Object error) {
    if (_reported || _disposed) return;
    _reported = true;
    onFailed?.call(
      error is OneSayError ? error : _unavailable('RTC media keys could not be refreshed.'),
    );
  }

  bool _isInstalled(_PlannedMediaKey key) {
    if (!key.legacy) {
      final int? current = _installedGenerations[key.identity];
      return current != null && current >= key.generation;
    }
    return _installedLegacyEpochs[key.identity]?.contains(key.generation) ?? false;
  }

  void _recordInstalled(_PlannedMediaKey key, {required bool receiver}) {
    if (!key.legacy) {
      final int? previous = _installedGenerations[key.identity];
      if (previous == null || key.generation > previous) {
        _installedGenerations[key.identity] = key.generation;
      }
    } else {
      final Set<int> epochs = _installedLegacyEpochs.putIfAbsent(key.identity, () => <int>{});
      epochs.add(key.generation);
      // Bounded bookkeeping: keep at most one ring of epochs per identity.
      if (epochs.length > ringSize) {
        final List<int> sorted = epochs.toList()..sort();
        epochs.removeAll(sorted.take(epochs.length - ringSize));
      }
    }
    if (receiver) _knownPeers.add(key.identity);
  }

  static int? _parseRfc3339Millis(String? value) {
    if (value == null || !_rfc3339Pattern.hasMatch(value)) return null;
    return DateTime.tryParse(value)?.millisecondsSinceEpoch;
  }

  static Uint8List? _decodeKey(String value) {
    if (value.length != 44 || !_base64KeyPattern.hasMatch(value)) return null;
    final Uint8List decoded;
    try {
      decoded = base64Decode(value);
    } on FormatException {
      return null;
    }
    if (decoded.length != mediaKeyByteLength) {
      OneSayCrypto.zeroizeBytes(decoded);
      return null;
    }
    return decoded;
  }

  _PlannedMediaKey _planGeneration(String identity, RTCMediaKeyGeneration? currentKey) {
    if (!_identityPattern.hasMatch(identity) || currentKey == null) throw _invalid();
    final int keyGeneration = currentKey.keyGeneration;
    if (keyGeneration < 0 ||
        keyGeneration > maxKeyGeneration ||
        currentKey.keyIndex != keyGeneration % ringSize) {
      throw _invalid();
    }
    final Uint8List? material = _decodeKey(currentKey.key);
    if (material == null) throw _invalid();
    return _PlannedMediaKey(
      identity: identity,
      legacy: false,
      generation: keyGeneration,
      keyIndex: currentKey.keyIndex,
      material: material,
    );
  }

  List<_PlannedMediaKey> _planLegacy(
    String identity,
    List<RTCMediaKeyEntry>? keys,
    int issuedAtMs,
    int windowEndMs,
  ) {
    if (!_identityPattern.hasMatch(identity) || keys == null || keys.isEmpty || keys.length > 2) {
      throw _invalid();
    }
    final int current = (issuedAtMs / _legacyEpochMs).floor();
    final List<_PlannedMediaKey> out = <_PlannedMediaKey>[];
    for (int position = 0; position < keys.length; position++) {
      final RTCMediaKeyEntry key = keys[position];
      final int? startsAtMs = _parseRfc3339Millis(key.startsAt);
      final int? endsAtMs = _parseRfc3339Millis(key.endsAt);
      final Uint8List? material = _decodeKey(key.key);
      if (startsAtMs == null ||
          endsAtMs == null ||
          material == null ||
          key.epoch != current + position ||
          key.keyIndex != key.epoch % ringSize ||
          startsAtMs != key.epoch * _legacyEpochMs ||
          endsAtMs != startsAtMs + _legacyEpochMs ||
          startsAtMs >= windowEndMs) {
        if (material != null) OneSayCrypto.zeroizeBytes(material);
        for (final _PlannedMediaKey previous in out) {
          OneSayCrypto.zeroizeBytes(previous.material);
        }
        throw _invalid();
      }
      out.add(
        _PlannedMediaKey(
          identity: identity,
          legacy: true,
          generation: key.epoch,
          keyIndex: key.keyIndex,
          material: material,
        ),
      );
    }
    return out;
  }

  static _RotationNotice? _parseRotationNotice(Uint8List payload, String expectedRoomId) {
    if (payload.isEmpty || payload.length > maxRotationNoticeBytes) return null;
    final String text;
    try {
      text = utf8.decode(payload);
    } on FormatException {
      return null;
    }
    // The reviver sees every property, so a repeated key is counted twice (duplicate keys are
    // rejected wherever the platform JSON parser reports each occurrence).
    int properties = 0;
    final Object? parsed;
    try {
      parsed = jsonDecode(
        text,
        reviver: (Object? key, Object? value) {
          if (key is String) properties += 1;
          return value;
        },
      );
    } on FormatException {
      return null;
    }
    if (parsed is! Map<String, Object?>) return null;
    if (properties != 5 ||
        parsed.length != 5 ||
        !parsed.containsKey('v') ||
        !parsed.containsKey('room_id') ||
        !parsed.containsKey('publisher_identity') ||
        !parsed.containsKey('key_generation') ||
        !parsed.containsKey('reason')) {
      return null;
    }
    final Object? version = parsed['v'];
    final Object? noticeRoomId = parsed['room_id'];
    final Object? publisherIdentity = parsed['publisher_identity'];
    final Object? keyGeneration = parsed['key_generation'];
    final Object? reason = parsed['reason'];
    if (version is! int || version != 1) return null;
    if (noticeRoomId is! String || noticeRoomId != expectedRoomId) return null;
    if (publisherIdentity is! String || !_identityPattern.hasMatch(publisherIdentity)) return null;
    if (keyGeneration is! int || keyGeneration < 0 || keyGeneration > maxKeyGeneration) return null;
    if (reason is! String || !_validNoticeReasons.contains(reason)) return null;
    return _RotationNotice(publisherIdentity, keyGeneration);
  }

  Future<void> _installKey(_PlannedMediaKey key) async {
    // The sink owns an independent copy; the decoded buffer is zeroed by the caller.
    try {
      await sink.installMediaKey(
        keyData: Uint8List.fromList(key.material),
        participantIdentity: key.identity,
        keyIndex: key.keyIndex,
      );
    } on OneSayError {
      rethrow;
    } on Object {
      throw _unavailable('RTC media key could not be installed.');
    }
  }

  Future<void> _activateSender(_PlannedMediaKey key) async {
    try {
      await sink.activateSenderKeyIndex(
        keyIndex: key.keyIndex,
        participantIdentity: key.identity,
      );
    } on OneSayError {
      rethrow;
    } on Object {
      throw _unavailable('RTC media key index could not be activated.');
    }
  }

  Future<bool> _refreshOnce() async {
    final RTCMediaKeysResource value = await _read();
    if (_disposed) return false;
    final int? issuedAtMs = _parseRfc3339Millis(value.issuedAt);
    if (value.connectionId != connectionId ||
        value.connectionGeneration != connectionGeneration ||
        value.mediaEncryption != 'e2ee' ||
        issuedAtMs == null ||
        value.receivers.length > maxReceivers) {
      throw _invalid();
    }

    final String? keyModel = value.keyModel;
    final bool generationMode = keyModel == 'generation';
    if (!generationMode && keyModel != null) throw _invalid();

    final List<_PlannedMediaKey> allPlanned = <_PlannedMediaKey>[];
    final List<_PlannedMediaKey> receivers = <_PlannedMediaKey>[];
    List<_PlannedMediaKey> sender = <_PlannedMediaKey>[];
    try {
      final Set<String> seenReceivers = <String>{};
      final RTCMediaKeySender? senderEntry = value.sender;
      if (generationMode) {
        for (final RTCMediaKeyReceiver receiver in value.receivers) {
          if (!seenReceivers.add(receiver.publisherIdentity)) {
            throw _unavailable('RTC media key response contains duplicate receiver identities.');
          }
          final _PlannedMediaKey planned = _planGeneration(receiver.publisherIdentity, receiver.currentKey);
          allPlanned.add(planned);
          receivers.add(planned);
        }
        if (senderEntry != null) {
          if (seenReceivers.contains(senderEntry.publisherIdentity)) {
            throw _unavailable('RTC media key response sender collides with receiver.');
          }
          final _PlannedMediaKey planned = _planGeneration(senderEntry.publisherIdentity, senderEntry.currentKey);
          allPlanned.add(planned);
          sender = <_PlannedMediaKey>[planned];
        }
      } else {
        // Legacy epoch view: the response window is validated against issued_at only.
        final int? windowEndMs = _parseRfc3339Millis(value.expiresAt);
        if (windowEndMs == null ||
            windowEndMs <= issuedAtMs ||
            windowEndMs - issuedAtMs > 2 * _legacyEpochMs) {
          throw _invalid();
        }
        for (final RTCMediaKeyReceiver receiver in value.receivers) {
          if (!seenReceivers.add(receiver.publisherIdentity)) {
            throw _unavailable('RTC media key response contains duplicate receiver identities.');
          }
          final List<_PlannedMediaKey> planned =
              _planLegacy(receiver.publisherIdentity, receiver.keys, issuedAtMs, windowEndMs);
          allPlanned.addAll(planned);
          receivers.addAll(planned);
        }
        if (senderEntry != null) {
          if (seenReceivers.contains(senderEntry.publisherIdentity)) {
            throw _unavailable('RTC media key response sender collides with receiver.');
          }
          final List<_PlannedMediaKey> planned =
              _planLegacy(senderEntry.publisherIdentity, senderEntry.keys, issuedAtMs, windowEndMs);
          allPlanned.addAll(planned);
          // The current epoch is installed LAST so it stays the latest sender index.
          sender = planned.reversed.toList();
        }
      }
    } on Object {
      for (final _PlannedMediaKey key in allPlanned) {
        OneSayCrypto.zeroizeBytes(key.material);
      }
      rethrow;
    }

    bool progressed = false;
    int installedReceivers = 0;
    try {
      // Receivers FIRST.
      for (final _PlannedMediaKey key in receivers) {
        if (_disposed) {
          OneSayCrypto.zeroizeBytes(key.material);
          continue;
        }
        if (_isInstalled(key)) {
          OneSayCrypto.zeroizeBytes(key.material);
          _knownPeers.add(key.identity);
          continue;
        }
        await _installKey(key);
        if (!_disposed) _recordInstalled(key, receiver: true);
        installedReceivers += 1;
        progressed = true;
      }

      // Local sender LAST, re-installed whenever anything was installed in this refresh.
      _observedResponse = true;
      _hasLocalSender = sender.isNotEmpty;
      bool installedAny = installedReceivers > 0;
      final List<_PlannedMediaKey> installedSender = <_PlannedMediaKey>[];
      for (final _PlannedMediaKey key in sender) {
        if (_disposed) {
          OneSayCrypto.zeroizeBytes(key.material);
          continue;
        }
        final bool fresh = !_isInstalled(key);
        if (!fresh && !installedAny) {
          OneSayCrypto.zeroizeBytes(key.material);
          continue;
        }
        await _installKey(key);
        installedAny = true;
        installedSender.add(key);
        if (fresh) progressed = true;
      }

      // Native LiveKit separates key install from the sender's active key index: activate the
      // last installed sender key once. The sender's keys count as installed only after that
      // activation returns, so a refresh after a failed activation installs and activates again.
      if (installedSender.isNotEmpty && !_disposed) {
        final _PlannedMediaKey lastInstalledSender = installedSender.last;
        await _activateSender(lastInstalledSender);
        if (!_disposed) {
          _activeSenderKeyIndex = lastInstalledSender.keyIndex;
          for (final _PlannedMediaKey key in installedSender) {
            _recordInstalled(key, receiver: false);
          }
        }
      }
      return progressed;
    } finally {
      for (final _PlannedMediaKey key in allPlanned) {
        OneSayCrypto.zeroizeBytes(key.material);
      }
    }
  }

  Future<bool> _runSingleFlight() {
    if (_disposed) return Future<bool>.error(_unavailable('RTC media keys are closed.'));
    final Future<bool>? existing = _inflight;
    if (existing != null) return existing;
    final Future<bool> started = _refreshOnce().whenComplete(() {
      _inflight = null;
    });
    _inflight = started;
    return started;
  }

  void _pruneSatisfiedPendingNotices() {
    final String? localId = _observedResponse && !_hasLocalSender ? _localIdentity?.call() : null;
    _pendingNoticeTargets.removeWhere((String identity, int targetGeneration) {
      if (localId != null && identity == localId) return true;
      final int? installed = _installedGenerations[identity];
      return installed != null && installed >= targetGeneration;
    });
  }

  bool _hasPendingWork() {
    _pruneSatisfiedPendingNotices();
    return _pendingGeneralRefresh || _pendingNoticeTargets.isNotEmpty;
  }

  void _clearPendingWork() {
    _pendingGeneralRefresh = false;
    _pendingNoticeTargets.clear();
  }

  void _triggerBackground(
    _MediaKeyTrigger trigger, {
    String? noticeIdentity,
    int? noticeGeneration,
  }) {
    if (_disposed) return;
    if (_inflight != null) {
      if (noticeIdentity != null && noticeGeneration != null) {
        final int? previous = _pendingNoticeTargets[noticeIdentity];
        if (previous == null || noticeGeneration > previous) {
          _pendingNoticeTargets[noticeIdentity] = noticeGeneration;
        }
      } else {
        _pendingGeneralRefresh = true;
      }
      return;
    }
    unawaited(
      _runSingleFlight().then<void>(
        (bool progressed) => _onBackgroundSuccess(trigger, progressed),
        onError: (Object error) => _onBackgroundFailure(error),
      ),
    );
  }

  void _onBackgroundSuccess(_MediaKeyTrigger trigger, bool progressed) {
    if (_disposed) return;
    _consecutiveFailures = 0;
    if (progressed) {
      _noProgressRetries = 0;
      _reported = false;
      _cancelRetryTimer();
    } else if (trigger == _MediaKeyTrigger.selfHeal) {
      _noProgressRetries += 1;
    }
    if (_hasPendingWork()) {
      _clearPendingWork();
      if (progressed || _noProgressRetries < maxBackoffRetries) {
        _triggerBackground(_MediaKeyTrigger.notice);
      }
    }
  }

  void _onBackgroundFailure(Object error) {
    if (_disposed) return;
    _clearPendingWork();
    if (error is OneSayError && !error.isRetryable) {
      _reportFailure(error);
      return;
    }
    _consecutiveFailures += 1;
    if (_consecutiveFailures <= maxBackoffRetries) {
      _scheduleBackoff(_MediaKeyTrigger.retry, _consecutiveFailures - 1);
    } else {
      _reportFailure(error);
    }
  }

  void _scheduleSelfHeal() {
    if (_disposed) return;
    if (_inflight != null) {
      if (_noProgressRetries < maxBackoffRetries && _consecutiveFailures < maxBackoffRetries) {
        _pendingGeneralRefresh = true;
      }
      return;
    }
    if (_cancelRetry != null) return;
    if (_noProgressRetries >= maxBackoffRetries || _consecutiveFailures >= maxBackoffRetries) return;
    if (_noProgressRetries == 0 && _consecutiveFailures == 0) {
      _triggerBackground(_MediaKeyTrigger.selfHeal);
    } else {
      final int attempt =
          _noProgressRetries > _consecutiveFailures ? _noProgressRetries : _consecutiveFailures;
      _scheduleBackoff(_MediaKeyTrigger.selfHeal, attempt - 1);
    }
  }

  void _scheduleBackoff(_MediaKeyTrigger trigger, int attempt) {
    if (_disposed || _cancelRetry != null) return;
    final int last = backoffDelays.length - 1;
    final int slot = attempt < 0 ? 0 : (attempt > last ? last : attempt);
    _cancelRetry = _oneShotTimer(backoffDelays[slot], () {
      _cancelRetry = null;
      if (!_disposed) _triggerBackground(trigger);
    });
  }

  static OneSayMediaKeyTimerCancel _defaultOneShotTimer(
    Duration duration,
    void Function() callback,
  ) {
    final Timer timer = Timer(duration, callback);
    return timer.cancel;
  }
}
