import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../control/generated/generated_models.dart';
import '../control/onesay_control_client.dart';
import '../control/onesay_error.dart';
import '../crypto/onesay_crypto.dart';

/// Sink that installs per-participant 32-byte E2EE media keys into LiveKit's key provider
/// and activates the current local sender key index when an epoch becomes active.
abstract interface class OneSayMediaKeySink {
  Future<void> installMediaKey({
    required Uint8List keyData,
    required String participantIdentity,
    required int keyIndex,
  });

  Future<void> activateSenderKeyIndex({
    required int keyIndex,
    required String participantIdentity,
  });
}

/// Non-fatal polling error reported to observers while existing installed keys remain active.
final class OneSayE2eeKeyPollErrorEvent {
  const OneSayE2eeKeyPollErrorEvent({
    required this.error,
    this.retainedExistingKeys = true,
  });

  final OneSayError error;

  /// Always `true`: transient polling errors retain existing keys and NEVER drop the active call.
  final bool retainedExistingKeys;
}

final class _InstalledKeyId {
  const _InstalledKeyId(this.identity, this.epoch);

  final String identity;
  final int epoch;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _InstalledKeyId && other.identity == identity && other.epoch == epoch);

  @override
  int get hashCode => Object.hash(identity, epoch);
}

final class _ValidatedKeyEntry {
  const _ValidatedKeyEntry({
    required this.identity,
    required this.epoch,
    required this.keyIndex,
    required this.startsAt,
    required this.encodedKey,
  });

  final String identity;
  final int epoch;
  final int keyIndex;
  final DateTime startsAt;
  final String encodedKey;
}

/// Opt-in 15-second E2EE media-key poller (`GET /v1/rtc/connections/{id}/media-keys`)
/// with pure-Dart RFC 5869 HKDF-SHA256 subkey derivation helper.
///
/// Key installation semantics:
/// - Installs receiver keys first so decryption is ready before any sender rotation.
/// - Stages all sender epochs in the 16-slot keyring (`keyIndex == epoch % 16`), activates
///   only the currently active sender epoch (`startsAt <= now`, with bootstrap fallback to
///   earliest staged epoch on initial activation), and schedules future sender epochs without
///   premature switch-over.
/// - Zeroizes temporary decoded key buffers immediately after handing copies to the sink.
/// - Transient HTTP / 429 / network failures retain existing installed keys and NEVER drop the call.
final class OneSayE2eeKeyPoller {
  static const Duration defaultPollInterval = Duration(seconds: 15);
  static const int mediaKeyByteLength = 32;
  static const int keyringSize = 16;

  OneSayE2eeKeyPoller({
    required this.connectionId,
    required this.connectionGeneration,
    required Future<RTCMediaKeysResource> Function() fetchKeys,
    required this.sink,
    Duration pollInterval = defaultPollInterval,
    this.onError,
    DateTime Function()? clock,
    Future<void> Function(Duration delay)? sleep,
  })  : _fetchKeys = fetchKeys,
        pollInterval = pollInterval < const Duration(milliseconds: 50)
            ? const Duration(milliseconds: 50)
            : pollInterval,
        _clock = clock ?? _defaultUtcClock,
        _sleep = sleep;

  /// Convenience constructor wired directly to [OneSayControlClient.getRtcMediaKeys].
  factory OneSayE2eeKeyPoller.withControlClient({
    required OneSayControlClient control,
    required String connectionId,
    required int connectionGeneration,
    required OneSayMediaKeySink sink,
    Duration pollInterval = defaultPollInterval,
    void Function(OneSayE2eeKeyPollErrorEvent event)? onError,
  }) {
    return OneSayE2eeKeyPoller(
      connectionId: connectionId,
      connectionGeneration: connectionGeneration,
      fetchKeys: () async => (await control.getRtcMediaKeys(connectionId)).value,
      sink: sink,
      pollInterval: pollInterval,
      onError: onError,
    );
  }

  /// Derives a fixed-length subkey from a 32-byte media key using RFC 5869 HKDF-SHA256.
  static Uint8List deriveMediaSubkey({
    required Uint8List rootKey,
    List<int>? salt,
    required String info,
    int length = mediaKeyByteLength,
  }) {
    if (rootKey.length != mediaKeyByteLength) {
      throw OneSayError.invalidInput(
        'E2EE root media key must be exactly $mediaKeyByteLength bytes.',
      );
    }
    return OneSayCrypto.hkdfSha256(
      ikm: rootKey,
      salt: salt,
      info: utf8.encode(info),
      length: length,
    );
  }

  final String connectionId;
  final int connectionGeneration;
  final Duration pollInterval;
  final OneSayMediaKeySink sink;
  final void Function(OneSayE2eeKeyPollErrorEvent event)? onError;

  final Future<RTCMediaKeysResource> Function() _fetchKeys;
  final DateTime Function() _clock;
  final Future<void> Function(Duration delay)? _sleep;

  final Set<_InstalledKeyId> _installedKeys = <_InstalledKeyId>{};
  Timer? _pollTimer;
  Timer? _pendingActivationTimer;
  int? _pendingActivationEpoch;
  bool _running = false;
  bool _stopped = false;
  bool _refreshInFlight = false;

  int _consecutiveFailureCount = 0;
  int _successfulPollCount = 0;
  int? _activeSenderEpoch;
  int? _activeSenderKeyIndex;

  int get installedKeyCount => _installedKeys.length;
  int get consecutiveFailureCount => _consecutiveFailureCount;
  int get successfulPollCount => _successfulPollCount;
  int? get activeSenderEpoch => _activeSenderEpoch;
  int? get activeSenderKeyIndex => _activeSenderKeyIndex;
  bool get isStopped => _stopped;

  /// Performs a single media-key fetch and installs any newly issued sender/receiver epoch keys.
  /// On failure, retains all previously installed keys, notifies [onError], and returns `false`.
  Future<bool> refreshOnce() async {
    if (_stopped || _refreshInFlight) return false;
    _refreshInFlight = true;
    try {
      final RTCMediaKeysResource resource = await _fetchKeys();
      if (_stopped) return false;
      await _applyResource(resource);
      if (_stopped) return false;
      _consecutiveFailureCount = 0;
      _successfulPollCount += 1;
      return true;
    } on Object catch (error) {
      if (_stopped) return false;
      _consecutiveFailureCount += 1;
      final OneSayError oneSayError = error is OneSayError
          ? error
          : OneSayError.networkUnavailable(
              'E2EE media key refresh failed: $error',
              isRetryable: true,
            );
      onError?.call(
        OneSayE2eeKeyPollErrorEvent(
          error: oneSayError,
          retainedExistingKeys: true,
        ),
      );
      return false;
    } finally {
      _refreshInFlight = false;
    }
  }

  /// Starts periodic polling every [pollInterval] (default 15 s).
  void start({bool immediateRefresh = true}) {
    if (_stopped || _running) return;
    _running = true;
    if (immediateRefresh) {
      unawaited(refreshOnce());
    }
    _pollTimer = Timer.periodic(pollInterval, (_) {
      if (_stopped) return;
      unawaited(refreshOnce());
    });
  }

  /// Stops periodic polling, cancels any pending sender rotation timer, and clears internal state.
  void stop() {
    _stopped = true;
    _running = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    _pendingActivationTimer?.cancel();
    _pendingActivationTimer = null;
    _pendingActivationEpoch = null;
    _activeSenderEpoch = null;
    _activeSenderKeyIndex = null;
    _installedKeys.clear();
  }

  Future<void> _applyResource(RTCMediaKeysResource resource) async {
    if (resource.connectionId != connectionId ||
        resource.connectionGeneration != connectionGeneration ||
        resource.mediaEncryption != 'e2ee') {
      throw OneSayError.responseInvalid(
        'RTC media key response does not match the active E2EE connection.',
        type: 'sdk.rtc_encryption',
      );
    }

    // Validate all receiver and sender entries up front before mutating the keyring.
    final List<_ValidatedKeyEntry> validatedReceivers = <_ValidatedKeyEntry>[];
    for (final RTCMediaKeyReceiver receiver in resource.receivers) {
      validatedReceivers.addAll(_validateEntries(receiver.keys ?? const <RTCMediaKeyEntry>[], receiver.publisherIdentity));
    }

    List<_ValidatedKeyEntry> validatedSender = <_ValidatedKeyEntry>[];
    final RTCMediaKeySender? sender = resource.sender;
    if (sender != null) {
      validatedSender = _validateEntries(sender.keys ?? const <RTCMediaKeyEntry>[], sender.publisherIdentity)
        ..sort((_ValidatedKeyEntry a, _ValidatedKeyEntry b) => a.epoch.compareTo(b.epoch));
    }

    // 1. Install receiver keys first so decryption is ready prior to sender rotation.
    for (final _ValidatedKeyEntry entry in validatedReceivers) {
      if (_stopped) return;
      await _installIfNeeded(entry);
      if (_stopped) return;
    }

    if (validatedSender.isEmpty || _stopped) return;

    // 2. Determine the currently active sender epoch BEFORE preloading sender keys so
    //    non-active/future epochs are installed first and the currently active epoch is
    //    installed LAST (ensuring upstream BaseKeyProvider._latestSetIndex[local] always
    //    points to the currently active epoch, never a future key).
    final DateTime currentTime = _clock().toUtc();
    _ValidatedKeyEntry? chosenActive;
    for (final _ValidatedKeyEntry entry in validatedSender) {
      if (!entry.startsAt.isAfter(currentTime)) {
        chosenActive = entry;
      }
    }
    if (chosenActive == null && _activeSenderEpoch == null) {
      chosenActive = validatedSender.first;
    }

    _ValidatedKeyEntry? targetActive;
    if (chosenActive != null &&
        (_activeSenderEpoch == null || chosenActive.epoch >= _activeSenderEpoch!)) {
      targetActive = chosenActive;
    } else if (_activeSenderEpoch != null) {
      for (final _ValidatedKeyEntry entry in validatedSender) {
        if (entry.epoch == _activeSenderEpoch) {
          targetActive = entry;
          break;
        }
      }
    }

    // 3. Stage non-active / future sender epochs FIRST.
    bool installedNonActiveSender = false;
    for (final _ValidatedKeyEntry entry in validatedSender) {
      if (_stopped) return;
      if (targetActive != null && entry.epoch == targetActive.epoch) {
        continue;
      }
      final bool didInstall = await _installIfNeeded(entry);
      if (_stopped) return;
      if (didInstall) {
        installedNonActiveSender = true;
      }
    }

    // 4. Install the currently active sender epoch LAST (re-installing if a non-active
    //    sender key was newly staged in this poll so BaseKeyProvider._latestSetIndex[local]
    //    remains pinned to the active epoch), then activate the active sender keyIndex.
    if (targetActive != null) {
      if (_stopped) return;
      await _installIfNeeded(targetActive, force: installedNonActiveSender);
      if (_stopped) return;
      if (_activeSenderEpoch == null || targetActive.epoch > _activeSenderEpoch!) {
        await sink.activateSenderKeyIndex(
          keyIndex: targetActive.keyIndex,
          participantIdentity: targetActive.identity,
        );
        if (_stopped) return;
        _activeSenderEpoch = targetActive.epoch;
        _activeSenderKeyIndex = targetActive.keyIndex;
      }
    }

    if (_stopped) return;

    // 5. Schedule next future sender epoch activation at its `startsAt` boundary.
    _ValidatedKeyEntry? nextFuture;
    for (final _ValidatedKeyEntry entry in validatedSender) {
      if (entry.startsAt.isAfter(currentTime) &&
          (_activeSenderEpoch == null || entry.epoch > _activeSenderEpoch!)) {
        nextFuture = entry;
        break;
      }
    }

    if (nextFuture != null) {
      _scheduleSenderActivation(nextFuture, currentTime);
    } else {
      _pendingActivationTimer?.cancel();
      _pendingActivationTimer = null;
      _pendingActivationEpoch = null;
    }
  }

  void _scheduleSenderActivation(_ValidatedKeyEntry nextEntry, DateTime currentTime) {
    if (_stopped) return;
    if (_pendingActivationEpoch == nextEntry.epoch && _pendingActivationTimer != null) {
      return;
    }
    _pendingActivationTimer?.cancel();
    _pendingActivationEpoch = nextEntry.epoch;

    Duration delay = nextEntry.startsAt.difference(currentTime);
    if (delay.isNegative) {
      delay = Duration.zero;
    } else if (delay > const Duration(hours: 1)) {
      delay = const Duration(hours: 1);
    }

    final Future<void> Function(Duration)? customSleep = _sleep;
    if (customSleep != null) {
      unawaited(_runScheduledActivationWithCustomSleep(customSleep, delay, nextEntry));
      return;
    }

    _pendingActivationTimer = Timer(delay, () {
      unawaited(_activateScheduledSenderKey(nextEntry));
    });
  }

  Future<void> _runScheduledActivationWithCustomSleep(
    Future<void> Function(Duration) customSleep,
    Duration delay,
    _ValidatedKeyEntry nextEntry,
  ) async {
    try {
      if (delay > Duration.zero) {
        await customSleep(delay);
      }
    } on Object {
      return;
    }
    await _activateScheduledSenderKey(nextEntry);
  }

  Future<void> _activateScheduledSenderKey(_ValidatedKeyEntry entry) async {
    if (_stopped) return;
    if (!_installedKeys.contains(_InstalledKeyId(entry.identity, entry.epoch))) return;
    if (_activeSenderEpoch != null && entry.epoch <= _activeSenderEpoch!) return;
    try {
      await sink.activateSenderKeyIndex(
        keyIndex: entry.keyIndex,
        participantIdentity: entry.identity,
      );
      if (_stopped) return;
      _activeSenderEpoch = entry.epoch;
      _activeSenderKeyIndex = entry.keyIndex;
      if (_pendingActivationEpoch == entry.epoch) {
        _pendingActivationEpoch = null;
        _pendingActivationTimer = null;
      }
    } on Object catch (error) {
      if (_stopped) return;
      final OneSayError oneSayError = error is OneSayError
          ? error
          : OneSayError.responseInvalid(
              'Failed to activate scheduled E2EE sender key index ${entry.keyIndex}: $error',
              type: 'sdk.rtc_encryption',
            );
      onError?.call(
        OneSayE2eeKeyPollErrorEvent(
          error: oneSayError,
          retainedExistingKeys: true,
        ),
      );
    }
  }

  List<_ValidatedKeyEntry> _validateEntries(List<RTCMediaKeyEntry> entries, String identity) {
    if (identity.isEmpty) {
      throw OneSayError.responseInvalid(
        'RTC media key publisher identity must not be empty.',
        type: 'sdk.rtc_encryption',
      );
    }
    final List<_ValidatedKeyEntry> validated = <_ValidatedKeyEntry>[];
    for (final RTCMediaKeyEntry entry in entries) {
      if (entry.epoch < 0) {
        throw OneSayError.responseInvalid(
          'RTC media key epoch ${entry.epoch} must be non-negative.',
          type: 'sdk.rtc_encryption',
        );
      }
      if (entry.keyIndex < 0 || entry.keyIndex >= keyringSize) {
        throw OneSayError.responseInvalid(
          'RTC media key index ${entry.keyIndex} is outside 0..<$keyringSize.',
          type: 'sdk.rtc_encryption',
        );
      }
      final int expectedIndex = entry.epoch % keyringSize;
      if (entry.keyIndex != expectedIndex) {
        throw OneSayError.responseInvalid(
          'RTC media key index ${entry.keyIndex} does not match epoch % $keyringSize ($expectedIndex).',
          type: 'sdk.rtc_encryption',
        );
      }
      final DateTime? startsAt = DateTime.tryParse(entry.startsAt)?.toUtc();
      final DateTime? endsAt = DateTime.tryParse(entry.endsAt)?.toUtc();
      if (startsAt == null || endsAt == null || !endsAt.isAfter(startsAt)) {
        throw OneSayError.responseInvalid(
          'RTC media key entry has an invalid starts_at / ends_at schedule window.',
          type: 'sdk.rtc_encryption',
        );
      }
      final Uint8List decoded;
      try {
        decoded = Uint8List.fromList(base64Decode(entry.key));
      } on FormatException {
        throw OneSayError.responseInvalid(
          'RTC media key material is not valid Base64.',
          type: 'sdk.rtc_encryption',
        );
      }
      final int decodedLength = decoded.length;
      OneSayCrypto.zeroizeBytes(decoded);
      if (decodedLength != mediaKeyByteLength) {
        throw OneSayError.responseInvalid(
          'RTC media key material must decode to $mediaKeyByteLength bytes.',
          type: 'sdk.rtc_encryption',
        );
      }
      validated.add(
        _ValidatedKeyEntry(
          identity: identity,
          epoch: entry.epoch,
          keyIndex: entry.keyIndex,
          startsAt: startsAt,
          encodedKey: entry.key,
        ),
      );
    }
    return validated;
  }

  Future<bool> _installIfNeeded(_ValidatedKeyEntry entry, {bool force = false}) async {
    if (_stopped) return false;
    final _InstalledKeyId keyId = _InstalledKeyId(entry.identity, entry.epoch);
    if (!force && _installedKeys.contains(keyId)) return false;

    final Uint8List keyBytes;
    try {
      keyBytes = Uint8List.fromList(base64Decode(entry.encodedKey));
    } on FormatException {
      throw OneSayError.responseInvalid(
        'RTC media key material is not valid Base64.',
        type: 'sdk.rtc_encryption',
      );
    }
    if (keyBytes.length != mediaKeyByteLength) {
      OneSayCrypto.zeroizeBytes(keyBytes);
      throw OneSayError.responseInvalid(
        'RTC media key material must decode to $mediaKeyByteLength bytes.',
        type: 'sdk.rtc_encryption',
      );
    }
    try {
      // Hand an independent copy to the sink so zeroizing our temporary decode buffer
      // in `finally` never clears key bytes retained by an async or native key provider.
      final Uint8List sinkCopy = Uint8List.fromList(keyBytes);
      await sink.installMediaKey(
        keyData: sinkCopy,
        participantIdentity: entry.identity,
        keyIndex: entry.keyIndex,
      );
      if (_stopped) return false;
      _installedKeys.add(keyId);
      return true;
    } finally {
      OneSayCrypto.zeroizeBytes(keyBytes);
    }
  }

  static DateTime _defaultUtcClock() => DateTime.now().toUtc();
}
