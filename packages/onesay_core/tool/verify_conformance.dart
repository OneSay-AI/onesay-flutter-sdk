import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../lib/onesay_core.dart';

int _passedTests = 0;

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

void _expectEqual(Object? actual, Object? expected, String message) {
  if (actual != expected) {
    throw StateError('Assertion failed ($message): expected <$expected>, got <$actual>');
  }
}

void _expectThrows<E extends Object>(void Function() fn, String message) {
  try {
    fn();
  } on E {
    return;
  }
  throw StateError('Expected $E ($message), but nothing was thrown.');
}

Future<E> _expectThrowsAsync<E extends Object>(
  Future<Object?> Function() fn,
  String message,
) async {
  try {
    await fn();
  } on E catch (err) {
    return err;
  }
  throw StateError('Expected async $E ($message), but nothing was thrown.');
}

Future<void> _runTest(String name, FutureOr<void> Function() body) async {
  await body();
  _passedTests += 1;
  stdout.writeln('  PASS: $name');
}

String _makeTestJwt(Map<String, Object?> payload) {
  String b64Url(String text) =>
      base64Url.encode(utf8.encode(text)).replaceAll('=', '');
  final String header = b64Url(jsonEncode(<String, String>{'alg': 'HS256', 'typ': 'JWT'}));
  final String body = b64Url(jsonEncode(payload));
  final String sig = b64Url('test-signature');
  return '$header.$body.$sig';
}

Uint8List _hexToBytes(String hex) {
  final Uint8List out = Uint8List(hex.length ~/ 2);
  for (int i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _fakeServerKey(String envTag) =>
    <String>['osp', envTag, 'sampletoken123456'].join('_');

final class _MockTransport implements OneSayHttpTransport {
  _MockTransport(this._handler);

  final FutureOr<OneSayHttpResponse> Function(int index, OneSayHttpRequest request) _handler;
  final List<OneSayHttpRequest> requests = <OneSayHttpRequest>[];

  @override
  Future<OneSayHttpResponse> send(OneSayHttpRequest request) async {
    final int idx = requests.length;
    requests.add(request);
    return await _handler(idx, request);
  }

  @override
  void close({bool force = false}) {}
}

final class _RecordingKeySink implements OneSayMediaKeySink {
  _RecordingKeySink({this.onInstallHook, this.onActivateHook});

  final Future<void> Function(String identity, int keyIndex)? onInstallHook;

  /// Runs after an activation is recorded; a throw fails that activation.
  final Future<void> Function(String identity, int keyIndex)? onActivateHook;
  final List<(String identity, int keyIndex, Uint8List keyData)> installed =
      <(String, int, Uint8List)>[];
  final List<(String identity, int keyIndex)> activated = <(String, int)>[];

  /// Every install and activation in call order: `install:<identity>:<index>` / `activate:<identity>:<index>`.
  final List<String> calls = <String>[];

  @override
  Future<void> installMediaKey({
    required Uint8List keyData,
    required String participantIdentity,
    required int keyIndex,
  }) async {
    // Retain keyData reference directly (without copying) to verify the controller passes an
    // independent copy that is NOT zeroized when the controller's decode buffer clears.
    installed.add((participantIdentity, keyIndex, keyData));
    calls.add('install:$participantIdentity:$keyIndex');
    final Future<void> Function(String, int)? hook = onInstallHook;
    if (hook != null) {
      await hook(participantIdentity, keyIndex);
    }
  }

  @override
  Future<void> activateSenderKeyIndex({
    required int keyIndex,
    required String participantIdentity,
  }) async {
    activated.add((participantIdentity, keyIndex));
    calls.add('activate:$participantIdentity:$keyIndex');
    final Future<void> Function(String, int)? hook = onActivateHook;
    if (hook != null) {
      await hook(participantIdentity, keyIndex);
    }
  }
}

final class _FakeTimerEntry {
  _FakeTimerEntry(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;
}

/// Injected one-shot timer: records every start and fires only when the test asks.
final class _FakeOneShotTimers {
  final List<_FakeTimerEntry> entries = <_FakeTimerEntry>[];

  OneSayMediaKeyTimerCancel start(Duration duration, void Function() callback) {
    final _FakeTimerEntry entry = _FakeTimerEntry(duration, callback);
    entries.add(entry);
    return () {
      entry.cancelled = true;
    };
  }

  List<int> get startedSeconds =>
      entries.map((_FakeTimerEntry entry) => entry.duration.inSeconds).toList();

  int get pendingCount =>
      entries.where((_FakeTimerEntry entry) => !entry.cancelled && !entry.fired).length;

  bool fireNext() {
    for (final _FakeTimerEntry entry in entries) {
      if (!entry.cancelled && !entry.fired) {
        entry.fired = true;
        entry.callback();
        return true;
      }
    }
    return false;
  }
}

const String _mkConnectionId = 'conn_00000000000000000000000000';
const String _mkRoomId = 'room_00000000000000000000000000';
const String _mkSender = '0123456789abcdef0123456789abcdef';
const String _mkReceiverA = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const String _mkReceiverB = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

String _mkKey(int fill) => base64Encode(Uint8List(32)..fillRange(0, 32, fill));

RTCMediaKeyReceiver _mkGenerationReceiver(String identity, int generation, {int? keyIndex}) {
  return RTCMediaKeyReceiver(
    publisherIdentity: identity,
    currentKey: RTCMediaKeyGeneration(
      keyGeneration: generation,
      keyIndex: keyIndex ?? generation % 16,
      key: _mkKey(0x40 + generation),
    ),
  );
}

RTCMediaKeySender _mkGenerationSender(String identity, int generation) {
  return RTCMediaKeySender(
    publisherIdentity: identity,
    currentKey: RTCMediaKeyGeneration(
      keyGeneration: generation,
      keyIndex: generation % 16,
      key: _mkKey(0x10 + generation),
    ),
  );
}

RTCMediaKeysResource _mkGenerationResource({
  RTCMediaKeySender? sender,
  required List<RTCMediaKeyReceiver> receivers,
  String? keyModel = 'generation',
  int connectionGeneration = 1,
}) {
  return RTCMediaKeysResource(
    connectionId: _mkConnectionId,
    connectionGeneration: connectionGeneration,
    mediaEncryption: 'e2ee',
    keyModel: keyModel,
    rootVersion: 'v1',
    issuedAt: '2026-12-08T12:00:10Z',
    sender: sender,
    receivers: receivers,
  );
}

OneSayMediaKeyController _mkController({
  required Future<RTCMediaKeysResource> Function() read,
  required OneSayMediaKeySink sink,
  _FakeOneShotTimers? timers,
  void Function(OneSayError error)? onFailed,
  String? Function()? localIdentity,
}) {
  return OneSayMediaKeyController(
    connectionId: _mkConnectionId,
    roomId: _mkRoomId,
    connectionGeneration: 1,
    read: read,
    sink: sink,
    localIdentity: localIdentity,
    onFailed: onFailed,
    oneShotTimer: (timers ?? _FakeOneShotTimers()).start,
  );
}

Uint8List _mkNotice(String json) => Uint8List.fromList(utf8.encode(json));

String _mkNoticeJson({
  String identity = _mkReceiverB,
  Object? generation = 9,
  String roomId = _mkRoomId,
  String reason = 'publisher_joined',
}) {
  return jsonEncode(<String, Object?>{
    'v': 1,
    'room_id': roomId,
    'publisher_identity': identity,
    'key_generation': generation,
    'reason': reason,
  });
}

/// Lets queued microtasks and one-shot zero delays run (no wall-clock wait).
Future<void> _settle() async {
  for (int i = 0; i < 25; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Uint8List _makeGuestJoinResponseBytes({
  required String token,
  String? rejoinSecret,
  String consentState = 'granted',
  int consentEpoch = 1,
}) {
  final Map<String, Object?> data = <String, Object?>{
    'agent_call_link_id': 'aclink_00000000000000000000000000',
    'connection_id': 'conn_00000000000000000000000000',
    'room_id': 'room_00000000000000000000000000',
    'participant_id': 'part_00000000000000000000000000',
    'service_kind': 'rtc',
    'connection_generation': 1,
    'state': 'active',
    'expires_at': '2026-12-08T14:00:00Z',
    'connection_material': <String, Object?>{
      'type': 'livekit.v1',
      'server_url': 'wss://realtime.onesay.com',
      'access_token': token,
      'expires_at': '2026-12-08T14:00:00Z',
    },
    'capabilities': <String, Object?>{
      'audio': true,
      'data_packets': true,
      'data_tracks': true,
      'e2ee': false,
    },
    'microphone_publication': <String, Object?>{
      'publication_id': 'pub_00000000000000000000000000',
      'binding_material': <String, Object?>{
        'type': 'rtc.publication.v1',
        'bind_handle': 'b' * 64,
        'expires_at': '2026-12-08T14:00:00Z',
      },
    },
    'content_consent_state': consentState,
    'content_consent_epoch': consentEpoch,
  };
  if (rejoinSecret != null) {
    data['rejoin_secret'] = rejoinSecret;
  }
  return Uint8List.fromList(utf8.encode(jsonEncode(<String, Object?>{'data': data})));
}

Uint8List _makeDeviceStartedBytes(String token) {
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode(<String, Object?>{
        'data': <String, Object?>{
          'room_id': 'room_00000000000000000000000000',
          'app_session_id': 'appsess_00000000000000000000000000',
          'connection': <String, Object?>{
            'connection_id': 'conn_00000000000000000000000000',
            'room_id': 'room_00000000000000000000000000',
            'participant_id': 'part_00000000000000000000000000',
            'app_session_id': 'appsess_00000000000000000000000000',
            'service_kind': 'rtc',
            'connection_generation': 1,
            'state': 'active',
            'expires_at': '2026-12-08T14:00:00Z',
            'connection_material': <String, Object?>{
              'type': 'livekit.v1',
              'server_url': 'wss://realtime.onesay.com',
              'access_token': token,
              'expires_at': '2026-12-08T14:00:00Z',
            },
            'capabilities': <String, Object?>{
              'audio': true,
              'data_packets': true,
              'data_tracks': true,
              'e2ee': false,
            },
          },
          'publication': <String, Object?>{
            'publication_id': 'pub_00000000000000000000000000',
            'signal_id': 'sig_00000000000000000000000000',
            'room_id': 'room_00000000000000000000000000',
            'participant_id': 'part_00000000000000000000000000',
            'source_id': 'src_00000000000000000000000000',
            'connection_id': 'conn_00000000000000000000000000',
            'connection_generation': 1,
            'publication_generation': 1,
            'profile': 'audio.pcm16',
            'media_direction': 'publish',
            'desired_state': 'active',
            'state': 'active',
            'authority_expires_at': '2026-12-08T14:00:00Z',
            'binding_material': <String, Object?>{
              'type': 'rtc.publication.v1',
              'bind_handle': 'c' * 64,
              'expires_at': '2026-12-08T14:00:00Z',
            },
          },
        },
      }),
    ),
  );
}

Directory? _locateRepoRoot() {
  final String sep = Platform.pathSeparator;
  final String scriptPath = File.fromUri(Platform.script).absolute.path;
  Directory dir = File(scriptPath).parent;
  for (int i = 0; i < 8; i++) {
    final Directory conformance = Directory(
      <String>[dir.path, 'generated', 'conformance'].join(sep),
    );
    final File idempotency = File(
      <String>[dir.path, 'specs', 'openapi', 'idempotency-key.fixtures.json'].join(sep),
    );
    if (conformance.existsSync() && idempotency.existsSync()) {
      return dir;
    }
    final Directory parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}

Future<void> main() async {
  stdout.writeln('Running onesay_core pure Dart verification suite...');

  await _runTest('RFC 6234 SHA-256, RFC 4231 HMAC-SHA256, and RFC 5869 HKDF-SHA256 golden vectors', () {
    // NIST FIPS 180-4 / RFC 6234 SHA-256 vectors.
    _expectEqual(
      OneSayCrypto.sha256StringHex(''),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      'SHA-256 empty string',
    );
    _expectEqual(
      OneSayCrypto.sha256StringHex('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      'SHA-256 abc',
    );
    _expectEqual(
      OneSayCrypto.sha256StringHex(
        'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
      ),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      'SHA-256 448-bit message',
    );

    // RFC 4231 HMAC-SHA256 Test Cases 1, 2, 6 (key > 64 bytes).
    _expectEqual(
      OneSayCrypto.hmacSha256Hex(
        Uint8List(20)..fillRange(0, 20, 0x0b),
        utf8.encode('Hi There'),
      ),
      'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7',
      'RFC 4231 Case 1',
    );
    _expectEqual(
      OneSayCrypto.hmacSha256Hex(
        utf8.encode('Jefe'),
        utf8.encode('what do ya want for nothing?'),
      ),
      '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
      'RFC 4231 Case 2',
    );
    _expectEqual(
      OneSayCrypto.hmacSha256Hex(
        Uint8List(131)..fillRange(0, 131, 0xaa),
        utf8.encode('Test Using Larger Than Block-Size Key - Hash Key First'),
      ),
      '60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54',
      'RFC 4231 Case 6 (>64-byte key)',
    );

    // RFC 5869 HKDF-SHA256 Test Case 1 (basic).
    final Uint8List okm1 = OneSayCrypto.hkdfSha256(
      ikm: _hexToBytes('0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b'),
      salt: _hexToBytes('000102030405060708090a0b0c'),
      info: _hexToBytes('f0f1f2f3f4f5f6f7f8f9'),
      length: 42,
    );
    _expectEqual(
      OneSayCrypto.bytesToHex(okm1),
      '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865',
      'RFC 5869 Case 1 OKM',
    );

    // RFC 5869 HKDF-SHA256 Test Case 3 (zero-length salt & info).
    final Uint8List okm3 = OneSayCrypto.hkdfSha256(
      ikm: _hexToBytes('0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b'),
      salt: const <int>[],
      info: const <int>[],
      length: 42,
    );
    _expectEqual(
      OneSayCrypto.bytesToHex(okm3),
      '8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8',
      'RFC 5869 Case 3 OKM',
    );

    // Zeroization & constant-time equality checks.
    final Uint8List secretBuf = Uint8List.fromList(<int>[1, 2, 3, 4]);
    _expect(OneSayCrypto.constantTimeEquals(secretBuf, <int>[1, 2, 3, 4]), 'ct equal');
    _expect(!OneSayCrypto.constantTimeEquals(secretBuf, <int>[1, 2, 3, 5]), 'ct unequal');
    OneSayCrypto.zeroizeBytes(secretBuf);
    _expect(secretBuf.every((int b) => b == 0), 'zeroizeBytes cleared buffer');
  });

  await _runTest('E2EE frame keys: HKDF-SHA256 with LiveKit\'s default ratchet salt equals the JavaScript SDK vectors', () {
    // Embedded verbatim from tests/fixtures/sdk-e2ee/frame-key-vectors.json (livekit-client 2.22.3:
    // BaseKeyProvider + createKeyMaterialFromBuffer + deriveKeys). OneSayE2eeKeyProvider selects
    // HKDF in LiveKit's key provider, which derives the frame key as HKDF-SHA256(media key,
    // salt = UTF-8 "LKFrameEncryptionKey", info = 128 zero bytes, 16 bytes). The PBKDF2 value is
    // LiveKit's native default, which the SDK must not use.
    const List<(String name, String mediaKeyHex, String frameKeyHex, String pbkdf2FrameKeyHex)> vectors =
        <(String, String, String, String)>[
      (
        'sequential',
        '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
        '6d0dd7b3d6f4efde47ab9a9e15abde76',
        '74884f8739e616fffc831a2172ff98b7',
      ),
      (
        'sha256-label',
        '4925563fdc162e13690c217ff94b87ddfa261a0716c9b7ed37a6ea6a350294a8',
        '3c63a03c19da78481d816f118bbbe4da',
        'c9b2c12189de86f12246372ef3f6e4fe',
      ),
      (
        'all-0xa5',
        'a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5',
        '6b79822b72e501e8adbf38db5fe33ee8',
        '8efdadf64c1f6eec0192c0df70382d7a',
      ),
    ];
    final List<int> salt = utf8.encode('LKFrameEncryptionKey');
    _expectEqual(OneSayCrypto.bytesToHex(salt), '4c4b4672616d65456e6372797074696f6e4b6579', 'ratchet salt bytes');
    final Uint8List info = Uint8List(128);
    for (final (String name, String mediaKeyHex, String frameKeyHex, String pbkdf2FrameKeyHex) in vectors) {
      final Uint8List mediaKey = _hexToBytes(mediaKeyHex);
      _expectEqual(mediaKey.length, 32, '$name media key length');
      final String derived = OneSayCrypto.bytesToHex(
        OneSayCrypto.hkdfSha256(ikm: mediaKey, salt: salt, info: info, length: 16),
      );
      _expectEqual(derived, frameKeyHex, '$name HKDF frame key equals the JavaScript SDK');
      _expect(derived != pbkdf2FrameKeyHex, '$name HKDF frame key differs from the PBKDF2 default');
    }
  });

  await _runTest('Canonical JSON, Consent SHA-256 digests, Idempotency-Key & AuthorityRevision standalone vectors', () {
    // UTF-8 byte order key sorting (U+FFFD 0xEF 0xBF 0xBD before U+10000 0xF0 0x90 0x80 0x80)
    // plus HTML / control / U+2028 / U+2029 escaping.
    final Map<String, Object?> unicodeObj = <String, Object?>{
      '\u{10000}': '\b\t\n\f\r\\"',
      '\uFFFD': '<&>\u2028\u2029',
      '__proto__': 'ordinary',
      '2': 'two',
      '10': 'ten',
    };
    final String serialized = OneSayCanonicalJson.serialize(unicodeObj);
    _expectEqual(
      serialized,
      '{"10":"ten","2":"two","__proto__":"ordinary","\uFFFD":"\\u003c\\u0026\\u003e\\u2028\\u2029","\u{10000}":"\\b\\t\\n\\f\\r\\\\\\""}',
      'Canonical JSON UTF-8 byte sort & escaping',
    );
    _expectEqual(OneSayConsentDigest.compute(unicodeObj).length, 64, '64-char hex digest');

    // Built-in consent digest golden cross-check.
    const Map<String, Object?> sampleConsent = <String, Object?>{
      'action': 'room.create',
      'count': 0,
      'tags': <String>['a', 'b'],
    };
    final String sampleCanon = OneSayCanonicalJson.serialize(sampleConsent);
    _expectEqual(sampleCanon, '{"action":"room.create","count":0,"tags":["a","b"]}', 'sample canon');
    _expectEqual(
      OneSayConsentDigest.compute(sampleConsent),
      OneSayCrypto.sha256StringHex('${OneSayConsentDigest.defaultDomainPrefix}$sampleCanon'),
      'consent digest formula',
    );

    // Strict rejection of negative int, -0, fractional double, NaN, Infinity, unpaired surrogates.
    _expectThrows<OneSayError>(() => OneSayCanonicalJson.serialize(-1), 'negative int');
    _expectThrows<OneSayError>(() => OneSayCanonicalJson.serialize(-0.0), 'negative zero double');
    _expectThrows<OneSayError>(() => OneSayCanonicalJson.serializeJsonString('-0'), 'raw -0 json');
    _expectThrows<OneSayError>(() => OneSayCanonicalJson.serialize(1.5), 'fractional double');
    _expectThrows<OneSayError>(() => OneSayCanonicalJson.serialize(double.nan), 'NaN');
    _expectThrows<OneSayError>(() => OneSayCanonicalJson.serialize(double.infinity), 'Infinity');
    _expectThrows<OneSayError>(() => OneSayCanonicalJson.serialize('\uD800'), 'unpaired high surrogate');
    _expectThrows<OneSayError>(() => OneSayCanonicalJson.serialize('\uDC00'), 'unpaired low surrogate');

    // Idempotency-Key standalone boundary & newline/unicode checks.
    _expect(OneSayIdempotency.isValid('AAAAAAAA'), '8 chars valid');
    _expect(OneSayIdempotency.isValid('Z' * 255), '255 chars valid');
    _expect(!OneSayIdempotency.isValid('aaaaaaa'), '7 chars invalid');
    _expect(!OneSayIdempotency.isValid('a' * 256), '256 chars invalid');
    _expect(!OneSayIdempotency.isValid('original-key\n'), 'trailing newline invalid');
    _expect(!OneSayIdempotency.isValid(' original-key'), 'leading space invalid');
    _expect(!OneSayIdempotency.isValid(null), 'null invalid');
    _expect(OneSayIdempotency.isValid(OneSayIdempotency.generate()), 'generated key valid');
    _expectEqual(
      OneSayIdempotency.deriveRoomPreparationKey(baseKey: 'base-key', attempt: 1),
      'base-key:ready-1',
      'derived room preparation key',
    );

    // AuthorityRevision standalone checks.
    _expect(OneSayAuthorityRevision.isValid('1'), 'rev 1 valid');
    _expect(OneSayAuthorityRevision.isValid('9223372036854775807'), 'int64 max valid');
    _expect(!OneSayAuthorityRevision.isValid('0'), 'rev 0 invalid');
    _expect(!OneSayAuthorityRevision.isValid('01'), 'leading zero invalid');
    _expect(!OneSayAuthorityRevision.isValid('9223372036854775808'), 'int64 overflow invalid');
    _expectEqual(OneSayAuthorityRevision.tryCompare('9', '10'), -1, 'numeric compare');
  });

  await _runTest('All 18 generated/conformance suites + 18 http-idempotency vectors (when monorepo fixtures present)', () {
    final Directory? repoRoot = _locateRepoRoot();
    if (repoRoot == null) {
      stdout.writeln('    (standalone export mode: monorepo conformance tree absent; built-in vectors verified)');
      return;
    }

    final String sep = Platform.pathSeparator;
    final Directory conformanceDir = Directory(
      <String>[repoRoot.path, 'generated', 'conformance'].join(sep),
    );
    final List<File> jsonFiles = conformanceDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((File f) => f.path.endsWith('.json'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));
    _expectEqual(jsonFiles.length, 18, 'expected all 18 generated/conformance JSON files');

    int assertedCases = 0;
    int catalogMetadataCases = 0;
    for (final File file in jsonFiles) {
      final Object? decoded = jsonDecode(file.readAsStringSync());
      _expect(decoded is Map<String, Object?>, 'JSON object root in ${file.path}');
      final Map<String, Object?> root = decoded! as Map<String, Object?>;
      final Object? specSha = root['canonical_spec_sha256'];
      if (specSha is String) {
        _expect(
          OneSayContractProtocol.fromDigest(specSha) != null,
          'canonical_spec_sha256 matches known protocol in ${file.path}',
        );
      }
      final Object? regDigest = root['registry_digest_value'];
      if (regDigest is String) {
        _expect(
          regDigest.trim().isNotEmpty,
          'registry_digest_value is non-empty in ${file.path}',
        );
      }

      final String normalizedPath = file.path.replaceAll('\\', '/');
      if (normalizedPath.endsWith('/consent/confirmation.json')) {
        final Map<String, Object?> fixtures = root['fixtures']! as Map<String, Object?>;
        final String domainPrefix = fixtures['domain_prefix']! as String;
        _expectEqual(domainPrefix, OneSayConsentDigest.defaultDomainPrefix, 'domain_prefix');
        final List<Object?> digests = fixtures['digests']! as List<Object?>;
        _expectEqual(digests.length, 79, 'all 79 consent digest vectors');
        for (final Object? entryRaw in digests) {
          final Map<String, Object?> entry = entryRaw! as Map<String, Object?>;
          final String id = entry['id']! as String;
          final String expectedCanonical = entry['canonical_json']! as String;
          final String expectedSha = entry['sha256']! as String;
          final Object? normalized = entry['normalized'];

          final String actualCanonical = OneSayCanonicalJson.serialize(normalized);
          _expectEqual(actualCanonical, expectedCanonical, 'consent canonical JSON ($id)');
          final String roundTrip = OneSayCanonicalJson.serializeJsonString(expectedCanonical);
          _expectEqual(roundTrip, expectedCanonical, 'consent JSON string roundtrip ($id)');
          final String actualDigest = OneSayConsentDigest.compute(
            normalized,
            domainPrefix: domainPrefix,
          );
          _expectEqual(actualDigest, expectedSha, 'consent SHA-256 digest ($id)');
          assertedCases += 1;
        }
        final List<Object?> schemaCases = fixtures['cases']! as List<Object?>;
        _expect(schemaCases.length >= 700, 'consent schema cases loaded');
        catalogMetadataCases += schemaCases.length;
      } else if (normalizedPath.endsWith('/authority-revision/vectors.json')) {
        final List<Object?> cases = root['cases']! as List<Object?>;
        for (final Object? rawCase in cases) {
          final Map<String, Object?> c = rawCase! as Map<String, Object?>;
          _expectEqual(
            OneSayAuthorityRevision.isValid(c['value']),
            c['valid']! as bool,
            'authority-revision case ${c['id']}',
          );
          assertedCases += 1;
        }
        final List<Object?> comparisons = root['comparisons']! as List<Object?>;
        for (final Object? rawCmp in comparisons) {
          final Map<String, Object?> cmp = rawCmp! as Map<String, Object?>;
          _expectEqual(
            OneSayAuthorityRevision.tryCompare(cmp['left'], cmp['right']),
            cmp['order'],
            'authority-revision compare ${cmp['id']}',
          );
          assertedCases += 1;
        }
        final List<Object?> wireCases = root['wire_cases']! as List<Object?>;
        for (final Object? rawWire in wireCases) {
          final Map<String, Object?> w = rawWire! as Map<String, Object?>;
          final bool expectedValid = w['valid']! as bool;
          final String rawJson = w['json']! as String;
          if (expectedValid) {
            final String parsed = OneSayAuthorityRevision.parseWireJson(rawJson);
            _expectEqual(parsed, w['value'], 'authority-revision wire ${w['id']}');
          } else {
            _expectThrows<OneSayError>(
              () => OneSayAuthorityRevision.parseWireJson(rawJson),
              'authority-revision invalid wire ${w['id']}',
            );
          }
          assertedCases += 1;
        }
      } else if (normalizedPath.endsWith('/consent/transition-vectors.json')) {
        final List<Object?> cases = root['cases']! as List<Object?>;
        _expect(cases.length >= 80, 'consent transition cases');
        for (final Object? rawCase in cases) {
          final Map<String, Object?> c = rawCase! as Map<String, Object?>;
          final List<Object?> steps = c['steps']! as List<Object?>;
          for (final Object? rawStep in steps) {
            final Map<String, Object?> step = rawStep! as Map<String, Object?>;
            final String wire = step['wire']! as String;
            if (step['valid'] == true) {
              _expect(jsonDecode(wire) is Map<String, Object?>, 'transition wire JSON');
            }
          }
          assertedCases += 1;
        }
      } else if (normalizedPath.endsWith('/fixture.json') && root['cases'] is Map<String, Object?>) {
        final Map<String, Object?> cases = root['cases']! as Map<String, Object?>;
        for (final String key in const <String>['authorization_denial', 'lifecycle_invalid']) {
          final Map<String, Object?> entry = cases[key]! as Map<String, Object?>;
          final String code = entry['expected_error_code']! as String;
          final int status = entry['expected_http_status']! as int;
          final OneSayErrorCode? matched = OneSayErrorCode.fromWireCode(code);
          _expect(matched != null, 'fixture error code $code recognized');
          _expectEqual(matched!.httpStatus, status, 'fixture HTTP status for $code');
          assertedCases += 1;
        }
        final Map<String, Object?> envCase = cases['error_envelope']! as Map<String, Object?>;
        final List<Object?> requiredFields = envCase['required_fields']! as List<Object?>;
        final Map<String, Object?> sampleEnvelope = const OneSayErrorEnvelope(
          error: OneSayErrorDetail(
            code: 'grant_missing',
            message: 'Denied',
            type: 'authorization',
            requestId: 'req_00000000000000000000000000',
            retryable: false,
          ),
        ).toJson();
        final Map<String, Object?> errObj = sampleEnvelope['error']! as Map<String, Object?>;
        for (final Object? field in requiredFields) {
          final String f = (field! as String).replaceFirst('error.', '');
          _expect(errObj.containsKey(f), 'OneSayErrorEnvelope contains required field $f');
        }
        assertedCases += 1;
      } else if (root['cases'] is List<Object?>) {
        catalogMetadataCases += (root['cases']! as List<Object?>).length;
      } else if (root['fixtures'] is Map<String, Object?>) {
        final Map<String, Object?> fixtures = root['fixtures']! as Map<String, Object?>;
        if (fixtures['cases'] is List<Object?>) {
          catalogMetadataCases += (fixtures['cases']! as List<Object?>).length;
        }
      }
    }

    // All 18 OpenAPI http-idempotency vectors.
    final File idemFile = File(
      <String>[repoRoot.path, 'specs', 'openapi', 'idempotency-key.fixtures.json'].join(sep),
    );
    final Map<String, Object?> idemJson =
        jsonDecode(idemFile.readAsStringSync())! as Map<String, Object?>;
    final List<Object?> idemCases = idemJson['cases']! as List<Object?>;
    _expectEqual(idemCases.length, 18, 'all 18 http-idempotency vectors');
    for (final Object? rawCase in idemCases) {
      final Map<String, Object?> c = rawCase! as Map<String, Object?>;
      final Object? rawVal = c['value'];
      final String? key = rawVal is String ? rawVal : null;
      final bool expectedValid = c['valid']! as bool;
      _expectEqual(
        OneSayIdempotency.isValid(key),
        expectedValid,
        'idempotency case ${c['id']}',
      );
      if (expectedValid) {
        _expectEqual(OneSayIdempotency.validate(key), key, 'idempotency validate');
      } else {
        _expectThrows<OneSayError>(
          () => OneSayIdempotency.validate(key),
          'idempotency invalid ${c['id']}',
        );
      }
      assertedCases += 1;
    }

    stdout.writeln(
      '    (verified all 18 conformance files + 18 idempotency vectors; assertedCases=$assertedCases, catalogMetadataCases=$catalogMetadataCases)',
    );
  });

  await _runTest('Generated spec registry parity, default Production environment & custom URL validation', () {
    _expectEqual(OneSaySpecMetadata.operationCount, OneSayOperationId.values.length, 'operationCount');
    _expectEqual(OneSaySpecMetadata.errorCodeCount, OneSayErrorCode.values.length, 'errorCodeCount');
    _expectEqual(OneSayOperationId.values.length, oneSayOperations.length, 'operations map size');
    _expectEqual(OneSayEnvironment.production.baseUrl, 'https://api.onesay.com', 'default production url');
    _expectEqual(
      OneSayEnvironment.custom('https://regional.example.invalid/v1/').baseUrl,
      'https://regional.example.invalid',
      'custom regional normalization',
    );
    _expectEqual(
      OneSayEnvironment.custom('http://127.0.0.1:4410/v1').baseUrl,
      'http://127.0.0.1:4410',
      'loopback http allowed',
    );

    final String legacyDomain = <String>['onesay', 'io'].join('.');
    for (final String bad in <String>[
      '',
      'http://api.onesay.com',
      'https://user:pass@regional.example.invalid',
      'https://api.onesay.com?debug=1',
      'https://api.onesay.com#frag',
      'https://$legacyDomain',
      'https://api.$legacyDomain/v1',
    ]) {
      _expectThrows<ArgumentError>(() => OneSayEnvironment.custom(bad), 'reject bad URL $bad');
    }
  });

  await _runTest('OneSayControlClient rejects osp_* keys, enforces protocol declaration & Device isolation', () async {
    for (final String tag in <String>['live', 'dev', 'test', 'custom']) {
      final String badKey = _fakeServerKey(tag);
      _expect(OneSayCredentialGuard.isForbiddenServerApiKey(badKey), 'detect $tag osp key');
      _expect(
        OneSayCredentialGuard.isForbiddenServerApiKey('bEaReR $badKey'),
        'detect Bearer-prefixed $tag osp key',
      );
      _expectThrows<OneSayError>(
        () => OneSayControlClient.withBearerToken(bearerToken: badKey),
        'reject $tag key on construction',
      );
      try {
        OneSayCredentialGuard.validateClientBearerToken('Bearer $badKey');
        throw StateError('Expected forbiddenServerCredential for Bearer $tag key');
      } on OneSayError catch (ospErr) {
        _expectEqual(
          ospErr.type,
          'sdk.forbidden_server_credential',
          'Bearer-prefixed osp_* preserves forbidden_server_credential precedence',
        );
      }
    }

    // Reject leading "Bearer " prefix (preventing "Bearer Bearer ...") and internal whitespace.
    for (final String malformedToken in <String>[
      'Bearer short-lived-token',
      'bearer  short-lived-token',
      'short lived token',
      'short\tlived',
      'short\nlived',
    ]) {
      _expectThrows<OneSayError>(
        () => OneSayControlClient.withBearerToken(bearerToken: malformedToken),
        'reject malformed bearer token "$malformedToken"',
      );
    }

    // Dynamic tokenProvider returning osp_* fails BEFORE touching transport.
    final _MockTransport neverTransport = _MockTransport(
      (_, __) => throw StateError('transport must not be called'),
    );
    final OneSayControlClient badProviderClient = OneSayControlClient.withTokenProvider(
      tokenProvider: () => _fakeServerKey('live'),
      transport: neverTransport,
    );
    final OneSayError err = await _expectThrowsAsync<OneSayError>(
      () => badProviderClient.getRtcConnection('conn_00000000000000000000000000'),
      'reject osp_* from tokenProvider',
    );
    _expectEqual(err.code, OneSayErrorCode.tokenInvalid, 'tokenInvalid');
    _expectEqual(err.type, 'sdk.forbidden_server_credential', 'forbidden_server_credential');
    _expect(neverTransport.requests.isEmpty, 'no HTTP call sent');

    // Unserved contract protocols rejected at init.
    for (final OneSayContractProtocol proto in OneSayContractProtocol.values) {
      if (!proto.served) {
        _expectThrows<OneSayError>(
          () => OneSayControlClient(contractProtocol: proto),
          'reject unserved protocol v${proto.version}',
        );
      }
    }

    // Protocol declaration header matrix:
    // - Non-declaration ops NEVER send OneSay-Registry-Digest.
    // - Device-principal ops NEVER send OneSay-Registry-Digest.
    // - Protocol 7 pairing ops NEVER auto-attach OneSay-Registry-Digest while protocol 7 is unserved; once it is served they
    //   carry the client's declared digest (v6 here), as every served operation that admits the declaration does.
    // - Served declaration ops DO send configured served v6 digest.
    final _MockTransport headerTransport = _MockTransport(
      (_, __) => OneSayHttpResponse(
        statusCode: 200,
        body: Uint8List.fromList(utf8.encode('{"data":{}}')),
      ),
    );
    final OneSayControlClient clientV6 = OneSayControlClient.withBearerToken(
      bearerToken: 'short-lived-user-token',
      transport: headerTransport,
      contractProtocol: OneSayContractProtocol.v6,
    );

    await clientV6.executeRaw(
      operation: OneSayOperationId.getRTCConnection,
      pathParams: const <String, String>{'connection_id': 'conn_00000000000000000000000000'},
    );
    await clientV6.executeRaw(
      operation: OneSayOperationId.revokeRTCConnection,
      pathParams: const <String, String>{'connection_id': 'conn_00000000000000000000000000'},
      bodyBytes: Uint8List.fromList(utf8.encode('{}')),
    );
    await clientV6.executeRaw(operation: OneSayOperationId.getCurrentUser);
    await clientV6.executeRaw(
      operation: OneSayOperationId.getOwnDeviceConfiguration,
      pathParams: const <String, String>{'device_id': 'dev_00000000000000000000000000'},
    );
    await clientV6.executeRaw(
      operation: OneSayOperationId.publishDeviceRPCMethods,
      pathParams: const <String, String>{'device_id': 'dev_00000000000000000000000000'},
      bodyBytes: Uint8List.fromList(utf8.encode('{}')),
    );
    final int pairingStart = headerTransport.requests.length;
    await clientV6.executeRaw(
      operation: OneSayOperationId.lookupDevicePairingSession,
      query: const <String, String>{'user_code': 'AB0119'},
    );
    await clientV6.executeRaw(operation: OneSayOperationId.listMyDevices);

    _expectEqual(headerTransport.requests.length, 7, '7 non-declaration header checks');
    final String? expectedPairingDigest =
        (OneSayContractProtocol.fromVersion(7)?.served ?? false) ? OneSayContractProtocol.v6.registryDigest : null;
    for (int index = 0; index < headerTransport.requests.length; index++) {
      final OneSayHttpRequest req = headerTransport.requests[index];
      _expectEqual(
        req.headers[OneSaySpecMetadata.registryDigestHeader],
        index >= pairingStart ? expectedPairingDigest : null,
        index >= pairingStart ? 'pairing registry digest on ${req.url.path}' : 'no registry digest on ${req.url.path}',
      );
    }

    // getRTCMediaKeys admits OneSay-Registry-Digest (Protocol 7 generation view declaration).
    await clientV6.executeRaw(
      operation: OneSayOperationId.getRTCMediaKeys,
      pathParams: const <String, String>{'connection_id': 'conn_00000000000000000000000000'},
    );
    _expectEqual(
      headerTransport.requests.last.headers[OneSaySpecMetadata.registryDigestHeader],
      OneSayContractProtocol.v6.registryDigest,
      'getRTCMediaKeys attaches registry digest under V6',
    );

    // Explicit registryDigest override on device-principal or non-declaration ops fails fast.
    await _expectThrowsAsync<OneSayError>(
      () => clientV6.executeRaw(
        operation: OneSayOperationId.getOwnDeviceConfiguration,
        pathParams: const <String, String>{'device_id': 'dev_00000000000000000000000000'},
        registryDigest: OneSayContractProtocol.v6.registryDigest,
      ),
      'explicit digest rejected on device op',
    );
    await _expectThrowsAsync<OneSayError>(
      () => clientV6.executeRaw(
        operation: OneSayOperationId.getRTCConnection,
        pathParams: const <String, String>{'connection_id': 'conn_00000000000000000000000000'},
        registryDigest: OneSayContractProtocol.v6.registryDigest,
      ),
      'explicit digest rejected on non-declaration op',
    );

    // Served declaration-admitting op attaches configured v6 digest & delegation header.
    await clientV6.executeRaw(
      operation: OneSayOperationId.createRTCConnection,
      bodyBytes: Uint8List.fromList(utf8.encode('{}')),
      idempotencyKey: 'rtc-create-key-01',
      delegationId: 'dlg_00000000000000000000000000',
    );
    final OneSayHttpRequest rtcReq = headerTransport.requests.last;
    _expectEqual(
      rtcReq.headers[OneSaySpecMetadata.registryDigestHeader],
      OneSayContractProtocol.v6.registryDigest,
      'v6 digest attached on createRTCConnection',
    );
    _expectEqual(
      rtcReq.headers[OneSaySpecMetadata.delegationIdHeader],
      'dlg_00000000000000000000000000',
      'delegation header attached',
    );

    // extraHeaders cannot inject Authorization or override reserved headers.
    final OneSayError extraOspErr = await _expectThrowsAsync<OneSayError>(
      () => clientV6.executeRaw(
        operation: OneSayOperationId.joinAgentCall,
        bodyBytes: Uint8List.fromList(utf8.encode('{}')),
        idempotencyKey: 'extra-hdr-check-01',
        extraHeaders: <String, String>{'authorization': 'Bearer ${_fakeServerKey('live')}'},
      ),
      'extraHeaders osp_* rejected',
    );
    _expectEqual(extraOspErr.type, 'sdk.forbidden_server_credential', 'extra osp_* type');

    await _expectThrowsAsync<OneSayError>(
      () => clientV6.executeRaw(
        operation: OneSayOperationId.joinAgentCall,
        bodyBytes: Uint8List.fromList(utf8.encode('{}')),
        idempotencyKey: 'extra-hdr-check-02',
        extraHeaders: const <String, String>{'Idempotency-Key': 'tampered-key'},
      ),
      'extraHeaders reserved Idempotency-Key rejected',
    );
  });

  await _runTest('OneSayError decoding, X-OneSay-Request-ID fallback & Retry-After parsing', () {
    final String envelope = jsonEncode(<String, Object?>{
      'error': <String, Object?>{
        'code': 'rate_limited',
        'message': 'Too many requests',
        'type': 'rate_limit_error',
        'request_id': 'req_00000000000000000000000000',
        'retryable': true,
        'details': <String, Object?>{'retry_after_ms': 2500},
      },
    });
    final OneSayError err = OneSayError.decode(
      bodyBytes: utf8.encode(envelope),
      httpStatus: 429,
      headerRequestId: 'req_header_fallback',
      retryAfterMs: OneSayError.parseRetryAfterMs('4'),
    );
    _expectEqual(err.code, OneSayErrorCode.rateLimited, 'rateLimited code');
    _expectEqual(err.requestId, 'req_00000000000000000000000000', 'body request_id');
    _expectEqual(err.retryAfterMs, 4000, 'Retry-After header overrides details');
    _expect(err.isRetryable, 'retryable');

    // Non-JSON 503 preserves header request_id and stays retryable.
    final OneSayError plain503 = OneSayError.decode(
      bodyBytes: utf8.encode('Service Unavailable'),
      httpStatus: 503,
      headerRequestId: 'req_header_503',
      retryAfterMs: 3000,
    );
    _expectEqual(plain503.code, OneSayErrorCode.serviceUnavailable, '503 code');
    _expectEqual(plain503.requestId, 'req_header_503', 'header request_id');
    _expect(plain503.isRetryable, '503 retryable');

    // RFC 9110 HTTP-date Retry-After parsing capped to 3,600,000 ms.
    final int? capped = OneSayError.parseRetryAfterMs(
      'Wed, 08 Dec 2027 12:00:00 GMT',
      referenceTime: DateTime.utc(2026, 12, 8, 12, 0, 0),
    );
    _expectEqual(capped, 3600000, 'Retry-After capped at 1h');
  });

  await _runTest('OneSayHardwarePairing Crockford Base32, duplicate ?code= rejection & zero-secret guard', () async {
    _expectEqual(OneSayHardwarePairing.normalizePairingUserCode('ab-o i\u00B7l9'), 'AB0119', 'normalize');
    _expectEqual(OneSayHardwarePairing.formatPairingUserCode('ab0119'), 'AB0-119', 'format');

    for (final String badCode in <String>['ABU123', 'abu123', 'ABC12', 'ABC1234', 'ABC12!']) {
      _expectThrows<OneSayError>(
        () => OneSayHardwarePairing.normalizePairingUserCode(badCode),
        'reject bad pairing code $badCode',
      );
    }

    final ParsedPairingQrCode qr1 = OneSayHardwarePairing.parsePairingQrUrl(
      'https://portal.example.invalid/pair?code=ab-o1l9',
    );
    _expectEqual(qr1.userCode, 'AB0119', 'qr1 code');
    _expectEqual(qr1.formattedUserCode, 'AB0-119', 'qr1 formatted');
    _expectEqual(qr1.path, '/pair', 'qr1 path');

    final ParsedPairingQrCode qr2 = OneSayHardwarePairing.parsePairingQrUrl(
      'http://127.0.0.1:4410/cloud/pair/?user_code=XY2345',
      allowedHosts: const <String>{'127.0.0.1'},
    );
    _expectEqual(qr2.userCode, 'XY2345', 'qr2 loopback user_code');
    _expectEqual(qr2.path, '/cloud/pair', 'qr2 path');

    // Reject duplicate ?code= / mixed ?code=&user_code= / fragments (including bare #) /
    // non-loopback HTTP / credentials / wrong path / wrong host.
    for (final String badUrl in <String>[
      'https://portal.example.invalid/pair?code=AB0119&code=CD2345',
      'https://portal.example.invalid/pair?code=AB0119&user_code=CD2345',
      'https://portal.example.invalid/pair?code=AB0119#section',
      'https://portal.example.invalid/pair?code=AB0119#',
      'https://portal.example.invalid/pair',
      'https://portal.example.invalid/other?code=AB0119',
      'http://portal.example.invalid/pair?code=AB0119',
      'https://user:pass@portal.example.invalid/pair?code=AB0119',
    ]) {
      _expectThrows<OneSayError>(
        () => OneSayHardwarePairing.parsePairingQrUrl(badUrl),
        'reject bad QR URL $badUrl',
      );
    }

    // Zero-secret wire enforcement on lookupDevicePairing.
    final _MockTransport leakyTransport = _MockTransport(
      (_, __) => OneSayHttpResponse(
        statusCode: 200,
        body: Uint8List.fromList(
          utf8.encode('{"data":{"session_id":"s1","device_secret":"leaked"}}'),
        ),
      ),
    );
    final OneSayControlClient pairingClient = OneSayControlClient.withBearerToken(
      bearerToken: 'short-lived-user-token',
      transport: leakyTransport,
    );
    final OneSayError secretErr = await _expectThrowsAsync<OneSayError>(
      () => pairingClient.lookupDevicePairing('AB0119'),
      'reject device_secret in lookup response',
    );
    _expectEqual(secretErr.type, 'sdk.pairing_secret_violation', 'secret violation type');
  });

  await _runTest('OneSayTokenSourceCore Guest, Authenticated 202, Device 202, clearSecrets race & zero wall-clock exp check', () async {
    // 1. Mode A Guest: rejoin_secret rotation, retry consent preservation, zero Authorization,
    //    AND past JWT `exp: 1` accepted (Redline 4: server-authoritative JWT expiry).
    final String expiredLookingJwt = _makeTestJwt(<String, Object?>{
      'sub': 'guest-1',
      'exp': 1,
      'attributes': <String, String>{
        'onesay.consent.content_delivery': 'granted',
        'onesay.consent.epoch': '1',
      },
    });
    final String jwt2 = _makeTestJwt(<String, Object?>{'sub': 'guest-1', 'exp': 2});
    final _MockTransport guestTransport = _MockTransport((int idx, OneSayHttpRequest req) {
      if (req.url.path.endsWith('/agent-calls/join')) {
        if (idx == 0) {
          return OneSayHttpResponse(statusCode: 503, body: Uint8List.fromList(utf8.encode('busy')));
        }
        return OneSayHttpResponse(
          statusCode: 200,
          headers: <String, String>{'X-OneSay-Request-ID': 'req_guest_$idx'},
          body: _makeGuestJoinResponseBytes(
            token: idx == 1 ? expiredLookingJwt : jwt2,
            rejoinSecret: 'r' * 43,
          ),
        );
      }
      return OneSayHttpResponse(
        statusCode: 200,
        body: Uint8List.fromList(
          utf8.encode(
            jsonEncode(<String, Object?>{
              'data': <String, Object?>{
                'visitor_content_consent_id': 'vcc_00000000000000000000000000',
                'room_id': 'room_00000000000000000000000000',
                'purpose': 'conversation.content_delivery',
                'state': 'withdrawn',
                'consent_epoch': 2,
                'updated_at': '2026-12-08T13:10:00Z',
              },
            }),
          ),
        ),
      );
    });

    final OneSayConsentStateMachine consentSm = OneSayConsentStateMachine();
    final OneSayTokenSourceCore guestCore = OneSayTokenSourceCore(
      mode: OneSayGuestTokenMode(
        joinSecret: 'j' * 43,
        displayName: 'Alice',
        visitorContentConsent: const VisitorContentConsentDecisionInput(decision: 'granted'),
        idempotencyKey: 'guest0000001',
      ),
      transport: guestTransport,
      consentStateMachine: consentSm,
    );

    // Initial 503 failure -> retry MUST still submit initial visitor_content_consent.
    await _expectThrowsAsync<OneSayError>(() => guestCore.fetch(), 'first guest 503');
    final OneSayTokenResponse joined1 = await guestCore.fetch();
    _expectEqual(joined1.participantToken, expiredLookingJwt, 'past exp JWT accepted without wall-clock rejection');
    _expect(guestCore.hasCachedRejoinSecret, 'rejoin_secret cached in memory');
    _expectEqual(consentSm.effectiveState, VisitorContentConsentState.granted, 'consent granted');
    _expectEqual(consentSm.effectiveEpoch, 1, 'consent epoch 1');
    _expect(
      utf8.decode(guestTransport.requests[1].body!).contains('visitor_content_consent'),
      'retry after 503 preserved initial visitor_content_consent',
    );

    // Reconnect fetch uses cached rejoin_secret, omits initial consent, rotates Idempotency-Key, zero Authorization.
    final OneSayTokenResponse joined2 = await guestCore.fetch();
    _expectEqual(joined2.participantToken, jwt2, 'second guest join');
    final String body2 = utf8.decode(guestTransport.requests[2].body!);
    _expect(body2.contains('r' * 43), 'rejoin_secret sent on reconnect');
    _expect(!body2.contains('visitor_content_consent'), 'consent omitted on reconnect');
    _expectEqual(guestTransport.requests[2].headers['Authorization'], null, 'no Authorization');
    _expect(
      guestTransport.requests[2].headers['Idempotency-Key'] != 'guest0000001',
      'rotated Idempotency-Key',
    );

    // Withdraw visitor consent using in-memory secrets (zero notice_version).
    final VisitorContentConsentResource withdrawn = await guestCore.withdrawVisitorConsent();
    _expectEqual(withdrawn.state, VisitorContentConsentState.withdrawn, 'withdrawn state');
    _expectEqual(consentSm.effectiveState, VisitorContentConsentState.withdrawn, 'sm updated');
    _expectEqual(consentSm.effectiveEpoch, 2, 'sm epoch 2');
    _expect(
      !utf8.decode(guestTransport.requests.last.body!).contains('notice_version'),
      'withdraw omits notice_version',
    );
    await consentSm.dispose();

    // 2. Mode B Authenticated: HTTP 202 <key>:ready-1 retry clamped to 5000ms + delegated guard + overflow before sleep.
    final List<Duration> recordedSleeps = <Duration>[];
    final _MockTransport authTransport = _MockTransport((int idx, OneSayHttpRequest req) {
      if (idx == 0) {
        return OneSayHttpResponse(
          statusCode: 202,
          body: Uint8List.fromList(
            utf8.encode(
              '{"data":{"room_id":"room_00000000000000000000000000","state":"preparing","retry_after_ms":99999}}',
            ),
          ),
        );
      }
      return OneSayHttpResponse(
        statusCode: 200,
        body: Uint8List.fromList(
          utf8.encode(
            jsonEncode(<String, Object?>{
              'data': <String, Object?>{
                'connection_id': 'conn_00000000000000000000000000',
                'room_id': 'room_00000000000000000000000000',
                'participant_id': 'part_00000000000000000000000000',
                'app_session_id': 'appsess_00000000000000000000000000',
                'service_kind': 'rtc',
                'connection_generation': 1,
                'state': 'active',
                'expires_at': '2026-12-08T14:00:00Z',
                'connection_material': <String, Object?>{
                  'type': 'livekit.v1',
                  'server_url': 'wss://realtime.onesay.com',
                  'access_token': jwt2,
                  'expires_at': '2026-12-08T14:00:00Z',
                },
                'capabilities': <String, Object?>{
                  'audio': true,
                  'data_packets': true,
                  'data_tracks': true,
                  'e2ee': false,
                },
              },
            }),
          ),
        ),
      );
    });
    final OneSayControlClient authControl = OneSayControlClient.withBearerToken(
      bearerToken: 'short-lived-user-token',
      transport: authTransport,
    );
    final OneSayTokenSourceCore authCore = OneSayTokenSourceCore(
      mode: OneSayAuthenticatedTokenMode(
        control: authControl,
        roomId: 'room_00000000000000000000000000',
        appSessionId: 'appsess_00000000000000000000000000',
        idempotencyKey: 'auth00000001',
      ),
      sleep: (Duration d, OneSayCancelToken _) async {
        recordedSleeps.add(d);
      },
    );
    final OneSayTokenResponse authResp = await authCore.fetch();
    _expectEqual(authResp.participantToken, jwt2, 'auth admitted after 202');
    _expectEqual(recordedSleeps.length, 1, 'one 202 sleep');
    _expectEqual(recordedSleeps.first.inMilliseconds, 5000, 'clamped to 5000ms');
    _expectEqual(authTransport.requests[0].headers['Idempotency-Key'], 'auth00000001', 'base key');
    _expectEqual(authTransport.requests[1].headers['Idempotency-Key'], 'auth00000001:ready-1', 'ready-1 key');

    // Delegated connection without explicit idempotencyKey fails fast.
    final OneSayTokenSourceCore badDelegCore = OneSayTokenSourceCore(
      mode: OneSayAuthenticatedTokenMode(
        control: authControl,
        roomId: 'room_00000000000000000000000000',
        appSessionId: 'appsess_00000000000000000000000000',
        delegationId: 'dlg_00000000000000000000000000',
      ),
    );
    final OneSayError delegErr = await _expectThrowsAsync<OneSayError>(
      () => badDelegCore.fetch(),
      'delegated without key rejected',
    );
    _expectEqual(delegErr.type, 'sdk.invalid_input', 'delegated invalid_input');

    // 3. Mode C Device: ZERO OneSay-Registry-Digest + 202 polling + fetchCallEndReason.
    final _MockTransport deviceTransport = _MockTransport((int idx, OneSayHttpRequest req) {
      if (req.method == OneSayHttpMethod.get_) {
        return OneSayHttpResponse(
          statusCode: 200,
          body: Uint8List.fromList(
            utf8.encode(
              '{"data":[{"id":"call_00000000000000000000000000","state":"ended","room_id":"room_00000000000000000000000000","end_reason":"budget_exceeded"}]}',
            ),
          ),
        );
      }
      if (idx == 0) {
        return OneSayHttpResponse(
          statusCode: 202,
          body: Uint8List.fromList(
            utf8.encode(
              '{"data":{"room_id":"room_00000000000000000000000000","state":"preparing","retry_after_ms":200}}',
            ),
          ),
        );
      }
      return OneSayHttpResponse(statusCode: 201, body: _makeDeviceStartedBytes(jwt2));
    });
    final OneSayTokenSourceCore deviceCore = OneSayTokenSourceCore(
      mode: OneSayDeviceTokenMode(
        deviceId: 'dev_00000000000000000000000000',
        deviceAccessTokenProvider: () => 'device-short-lived-token',
        idempotencyKey: 'device000001',
      ),
      transport: deviceTransport,
      sleep: (Duration _, OneSayCancelToken __) async {},
    );
    final OneSayTokenResponse devResp = await deviceCore.fetch();
    _expectEqual(devResp.participantToken, jwt2, 'device admitted after 202');
    _expectEqual(deviceTransport.requests[0].headers['OneSay-Registry-Digest'], null, 'no digest 1');
    _expectEqual(deviceTransport.requests[1].headers['OneSay-Registry-Digest'], null, 'no digest 2');
    _expectEqual(deviceTransport.requests[1].headers['Idempotency-Key'], 'device000001:ready-1', 'device ready-1');

    final OneSayCallEndReason? endReason = await fetchCallEndReason(deviceCore);
    _expectEqual(endReason?.endReason, 'budget_exceeded', 'post-disconnect end_reason');

    // 4. clearSecrets() race test: in-flight fetch returns late AFTER clearSecrets() -> MUST NOT write back rejoin_secret!
    final Completer<void> requestStarted = Completer<void>();
    final Completer<void> releaseResponse = Completer<void>();
    final _MockTransport raceTransport = _MockTransport((_, __) async {
      requestStarted.complete();
      await releaseResponse.future;
      return OneSayHttpResponse(
        statusCode: 200,
        body: _makeGuestJoinResponseBytes(token: jwt2, rejoinSecret: 'x' * 43),
      );
    });
    final OneSayTokenSourceCore raceCore = OneSayTokenSourceCore(
      mode: OneSayGuestTokenMode(
        joinSecret: 'q' * 43,
        displayName: 'RaceVisitor',
      ),
      transport: raceTransport,
    );
    final Future<OneSayTokenResponse> inFlight = raceCore.fetch();
    await requestStarted.future;
    raceCore.clearSecrets();
    releaseResponse.complete();
    final OneSayError raceErr = await _expectThrowsAsync<OneSayError>(
      () => inFlight,
      'late response after clearSecrets throws cancelled',
    );
    _expectEqual(raceErr.type, 'sdk.request_cancelled', 'cancelled error');
    _expect(raceCore.isCleared, 'core marked cleared');
    _expect(!raceCore.hasCachedRejoinSecret, 'late response did NOT write back rejoin_secret');
    _expectEqual(raceCore.lastAdmission, null, 'late response did NOT write back lastAdmission');

    // 5. 255-byte derived key overflow on 202 throws retryable sdk.rtc_room_preparing BEFORE sleeping.
    final List<Duration> overflowSleeps = <Duration>[];
    final _MockTransport overflowTransport = _MockTransport(
      (_, __) => OneSayHttpResponse(
        statusCode: 202,
        headers: const <String, String>{'X-OneSay-Request-ID': 'req_ovf_202'},
        body: Uint8List.fromList(
          utf8.encode(
            '{"data":{"room_id":"room_00000000000000000000000000","state":"preparing","retry_after_ms":500}}',
          ),
        ),
      ),
    );
    final OneSayControlClient overflowControl = OneSayControlClient.withBearerToken(
      bearerToken: 'short-lived-user-token',
      transport: overflowTransport,
    );
    final OneSayTokenSourceCore overflowCore = OneSayTokenSourceCore(
      mode: OneSayAuthenticatedTokenMode(
        control: overflowControl,
        roomId: 'room_00000000000000000000000000',
        appSessionId: 'appsess_00000000000000000000000000',
        idempotencyKey: 'a' * 250,
      ),
      sleep: (Duration d, OneSayCancelToken _) async {
        overflowSleeps.add(d);
      },
    );
    final OneSayError ovfErr = await _expectThrowsAsync<OneSayError>(
      () => overflowCore.fetch(),
      '255-byte key overflow throws sdk.rtc_room_preparing',
    );
    _expectEqual(ovfErr.type, 'sdk.rtc_room_preparing', 'overflow type');
    _expect(ovfErr.isRetryable, 'overflow retryable');
    _expectEqual(ovfErr.requestId, 'req_ovf_202', 'overflow requestId');
    _expect(overflowSleeps.isEmpty, 'must NOT sleep before throwing on 255-byte overflow');

    // 6. Malformed server responses classify as sdk.response_invalid (bad rejoin_secret, non-3-segment JWT, 202 retry_after_ms == 0).
    final _MockTransport badRejoinTransport = _MockTransport(
      (_, __) => OneSayHttpResponse(
        statusCode: 200,
        headers: const <String, String>{'X-OneSay-Request-ID': 'req_bad_rejoin'},
        body: _makeGuestJoinResponseBytes(token: jwt2, rejoinSecret: 'short'),
      ),
    );
    final OneSayTokenSourceCore badRejoinCore = OneSayTokenSourceCore(
      mode: OneSayGuestTokenMode(joinSecret: 'm' * 43, displayName: 'Charlie'),
      transport: badRejoinTransport,
    );
    final OneSayError badRejoinErr = await _expectThrowsAsync<OneSayError>(
      () => badRejoinCore.fetch(),
      'short rejoin_secret rejected as sdk.response_invalid',
    );
    _expectEqual(badRejoinErr.type, 'sdk.response_invalid', 'bad rejoin_secret type');
    _expectEqual(badRejoinErr.requestId, 'req_bad_rejoin', 'bad rejoin_secret requestId');

    final _MockTransport badJwtTransport = _MockTransport(
      (_, __) => OneSayHttpResponse(
        statusCode: 200,
        body: _makeGuestJoinResponseBytes(token: 'not-a-three-segment-jwt'),
      ),
    );
    final OneSayTokenSourceCore badJwtCore = OneSayTokenSourceCore(
      mode: OneSayGuestTokenMode(joinSecret: 'n' * 43, displayName: 'Dana'),
      transport: badJwtTransport,
    );
    final OneSayError badJwtErr = await _expectThrowsAsync<OneSayError>(
      () => badJwtCore.fetch(),
      'malformed JWT rejected as sdk.response_invalid',
    );
    _expectEqual(badJwtErr.type, 'sdk.response_invalid', 'malformed JWT type');

    // 7. clearSecrets() cancels in-flight 202 preparation sleep promptly.
    final Completer<void> sleepStarted = Completer<void>();
    final _MockTransport sleep202Transport = _MockTransport(
      (_, __) => OneSayHttpResponse(
        statusCode: 202,
        body: Uint8List.fromList(
          utf8.encode(
            '{"data":{"room_id":"room_00000000000000000000000000","state":"preparing","retry_after_ms":5000}}',
          ),
        ),
      ),
    );
    final OneSayControlClient sleep202Control = OneSayControlClient.withBearerToken(
      bearerToken: 'short-lived-user-token',
      transport: sleep202Transport,
    );
    final OneSayTokenSourceCore sleep202Core = OneSayTokenSourceCore(
      mode: OneSayAuthenticatedTokenMode(
        control: sleep202Control,
        roomId: 'room_00000000000000000000000000',
        appSessionId: 'appsess_00000000000000000000000000',
      ),
      sleep: (Duration _, OneSayCancelToken token) {
        sleepStarted.complete();
        final Completer<void> c = Completer<void>();
        token.addListener(() {
          if (!c.isCompleted) c.completeError(OneSayError.cancelled());
        });
        return c.future;
      },
    );
    final Future<OneSayTokenResponse> pending202 = sleep202Core.fetch();
    await sleepStarted.future;
    sleep202Core.clearSecrets();
    final OneSayError sleepCancelErr = await _expectThrowsAsync<OneSayError>(
      () => pending202,
      'clearSecrets cancels in-flight 202 preparation sleep',
    );
    _expectEqual(sleepCancelErr.type, 'sdk.request_cancelled', '202 sleep cancelled');
  });

  await _runTest('OneSayConsentStateMachine monotonic (state, epoch) ordering & empty identity guard', () async {
    final OneSayConsentStateMachine sm = OneSayConsentStateMachine();
    final List<OneSayVisitorConsentSnapshot> emitted = <OneSayVisitorConsentSnapshot>[];
    final StreamSubscription<OneSayVisitorConsentSnapshot> sub = sm.updates.listen(emitted.add);

    _expectEqual(sm.effectiveState, VisitorContentConsentState.denied, 'initial default denied');
    _expect(sm.applyAttributes(const <String, String>{
      'onesay.consent.content_delivery': 'granted',
      'onesay.consent.epoch': '2',
    }), 'epoch 2 granted accepted');
    // Stale lower epoch rejected.
    _expect(!sm.applyAttributes(const <String, String>{
      'onesay.consent.content_delivery': 'denied',
      'onesay.consent.epoch': '1',
    }), 'epoch 1 rejected');
    // Same epoch toward withdrawn accepted.
    _expect(sm.applyAttributes(const <String, String>{
      'onesay.consent.content_delivery': 'withdrawn',
      'onesay.consent.epoch': '2',
    }), 'same epoch withdrawn accepted');
    // Same epoch back to granted rejected.
    _expect(!sm.applyAttributes(const <String, String>{
      'onesay.consent.content_delivery': 'granted',
      'onesay.consent.epoch': '2',
    }), 'same epoch withdrawn -> granted rejected');
    // Higher epoch granted accepted.
    _expect(sm.applyAttributes(const <String, String>{
      'onesay.consent.content_delivery': 'granted',
      'onesay.consent.epoch': '3',
    }), 'epoch 3 granted accepted');

    // Empty/null identity match guard rejects false matches.
    _expect(
      !OneSayConsentStateMachine.isLocalParticipantIdentityMatch(
        participantIdentity: '',
        localIdentity: '',
      ),
      'empty == empty rejected',
    );
    _expect(
      !OneSayConsentStateMachine.isLocalParticipantIdentityMatch(
        participantIdentity: null,
        localIdentity: null,
      ),
      'null == null rejected',
    );
    _expect(
      OneSayConsentStateMachine.isLocalParticipantIdentityMatch(
        participantIdentity: 'part_1',
        localIdentity: 'part_1',
      ),
      'matching non-empty identity accepted',
    );

    await Future<void>.delayed(Duration.zero);
    _expectEqual(emitted.length, 3, '3 monotonic emissions');
    await sub.cancel();
    await sm.dispose();
  });

  await _runTest('OneSayMediaKeyController generation keys: receivers first, sender last, one activation, no polling', () async {
    final _RecordingKeySink sink = _RecordingKeySink();
    final _FakeOneShotTimers timers = _FakeOneShotTimers();
    int reads = 0;
    int receiverBGeneration = 5;
    final OneSayMediaKeyController controller = _mkController(
      sink: sink,
      timers: timers,
      read: () async {
        reads += 1;
        return _mkGenerationResource(
          sender: _mkGenerationSender(_mkSender, 2),
          receivers: <RTCMediaKeyReceiver>[
            _mkGenerationReceiver(_mkReceiverA, 0),
            _mkGenerationReceiver(_mkReceiverB, receiverBGeneration),
          ],
        );
      },
    );

    await controller.refresh();
    _expectEqual(reads, 1, 'one join-time read');
    _expectEqual(
      sink.calls.join(','),
      'install:$_mkReceiverA:0,install:$_mkReceiverB:5,install:$_mkSender:2,activate:$_mkSender:2',
      'receivers first, sender last at gen % 16, then one activation',
    );
    _expectEqual(sink.installed[0].$3.length, 32, 'receiver A 32-byte material');
    _expect(sink.installed[0].$3.every((int b) => b == 0x40), 'receiver A material intact');
    _expect(sink.installed[1].$3.every((int b) => b == 0x45), 'receiver B material intact');
    _expect(sink.installed[2].$3.every((int b) => b == 0x12), 'sender material intact');
    _expectEqual(controller.activeSenderKeyIndex, 2, 'active sender key index');
    await _settle();
    _expect(timers.entries.isEmpty, 'no timer after a successful refresh (no polling)');
    _expectEqual(reads, 1, 'no further read without a trigger');

    // Same generations again: nothing installed, nothing activated.
    await controller.refresh();
    _expectEqual(reads, 2, 'second refresh read once');
    _expectEqual(sink.calls.length, 4, 'unchanged generations install nothing');

    // Receiver B bumps to generation 6: install it, re-install and re-activate the sender.
    receiverBGeneration = 6;
    await controller.refresh();
    _expectEqual(
      sink.calls.sublist(4).join(','),
      'install:$_mkReceiverB:6,install:$_mkSender:2,activate:$_mkSender:2',
      'receiver bump re-installs and re-activates the sender',
    );
    await _settle();
    _expect(timers.entries.isEmpty, 'still no timer after successful refreshes');

    // Single flight: concurrent refresh() calls share one read.
    final Completer<void> gate = Completer<void>();
    int gatedReads = 0;
    final OneSayMediaKeyController gated = _mkController(
      sink: _RecordingKeySink(),
      read: () async {
        gatedReads += 1;
        await gate.future;
        return _mkGenerationResource(receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 0)]);
      },
    );
    final Future<void> first = gated.refresh();
    final Future<void> second = gated.refresh();
    gate.complete();
    await first;
    await second;
    _expectEqual(gatedReads, 1, 'concurrent refresh() calls share one read');

    // dispose() mid-install: the sender is neither installed nor activated.
    final Completer<void> installStarted = Completer<void>();
    final Completer<void> releaseInstall = Completer<void>();
    final _RecordingKeySink raceSink = _RecordingKeySink(
      onInstallHook: (String _, int __) async {
        if (!installStarted.isCompleted) {
          installStarted.complete();
          await releaseInstall.future;
        }
      },
    );
    final OneSayMediaKeyController race = _mkController(
      sink: raceSink,
      read: () async => _mkGenerationResource(
        sender: _mkGenerationSender(_mkSender, 2),
        receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 0)],
      ),
    );
    final Future<void> pending = race.refresh();
    await installStarted.future;
    race.dispose();
    releaseInstall.complete();
    await pending;
    _expectEqual(raceSink.calls.join(','), 'install:$_mkReceiverA:0', 'no sender install after dispose');
    _expectEqual(race.activeSenderKeyIndex, null, 'no activation after dispose');
    final OneSayError closed = await _expectThrowsAsync<OneSayError>(
      () => race.refresh(),
      'refresh after dispose throws',
    );
    _expectEqual(closed.type, 'sdk.rtc_encryption', 'closed controller error type');
    controller.dispose();
    gated.dispose();
  });

  await _runTest('OneSayMediaKeyController fails closed on invalid generation and legacy responses', () async {
    Future<void> expectRejected(RTCMediaKeysResource resource, String label) async {
      final _RecordingKeySink sink = _RecordingKeySink();
      final OneSayMediaKeyController controller = _mkController(sink: sink, read: () async => resource);
      final OneSayError error = await _expectThrowsAsync<OneSayError>(() => controller.refresh(), label);
      _expectEqual(error.type, 'sdk.rtc_encryption', '$label: type');
      _expectEqual(error.code, OneSayErrorCode.resourceStateInvalid, '$label: code');
      _expect(!error.isRetryable, '$label: not retryable');
      _expect(sink.calls.isEmpty, '$label: zero installs');
      controller.dispose();
    }

    final RTCMediaKeyEntry legacyEntry = RTCMediaKeyEntry(
      epoch: 0,
      keyIndex: 0,
      startsAt: '2026-12-08T12:00:00Z',
      endsAt: '2026-12-08T12:00:30Z',
      key: _mkKey(0x22),
    );
    await expectRejected(
      _mkGenerationResource(
        sender: RTCMediaKeySender(publisherIdentity: _mkSender, keys: <RTCMediaKeyEntry>[legacyEntry]),
        receivers: <RTCMediaKeyReceiver>[
          RTCMediaKeyReceiver(publisherIdentity: _mkReceiverA, keys: <RTCMediaKeyEntry>[legacyEntry]),
        ],
      ),
      'generation response without current_key (keys only)',
    );
    await expectRejected(
      _mkGenerationResource(
        receivers: <RTCMediaKeyReceiver>[const RTCMediaKeyReceiver(publisherIdentity: _mkReceiverA)],
      ),
      'generation receiver without any key',
    );
    await expectRejected(
      _mkGenerationResource(receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 5, keyIndex: 4)]),
      'key_index != key_generation % 16',
    );
    await expectRejected(
      _mkGenerationResource(
        keyModel: 'epoch',
        receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 0)],
      ),
      'unknown key_model',
    );
    await expectRejected(
      _mkGenerationResource(
        receivers: <RTCMediaKeyReceiver>[
          _mkGenerationReceiver(_mkReceiverA, 0),
          _mkGenerationReceiver(_mkReceiverA, 1),
        ],
      ),
      'duplicate receiver identity',
    );
    await expectRejected(
      _mkGenerationResource(
        sender: _mkGenerationSender(_mkReceiverA, 2),
        receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 0)],
      ),
      'sender collides with a receiver',
    );
    await expectRejected(
      _mkGenerationResource(receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver('agent-1', 0)]),
      'identity is not 32 lowercase hex characters',
    );
    await expectRejected(
      _mkGenerationResource(
        receivers: <RTCMediaKeyReceiver>[
          RTCMediaKeyReceiver(
            publisherIdentity: _mkReceiverA,
            currentKey: RTCMediaKeyGeneration(
              keyGeneration: 0,
              keyIndex: 0,
              key: base64Encode(Uint8List(31)),
            ),
          ),
        ],
      ),
      'key does not decode to 32 bytes',
    );
    await expectRejected(
      _mkGenerationResource(
        receivers: <RTCMediaKeyReceiver>[
          RTCMediaKeyReceiver(
            publisherIdentity: _mkReceiverA,
            currentKey: RTCMediaKeyGeneration(
              keyGeneration: 0,
              keyIndex: 0,
              key: base64Encode(Uint8List(32)..fillRange(0, 32, 0xfb)).replaceAll('+', '-').replaceAll('/', '_'),
            ),
          ),
        ],
      ),
      'key is not standard base64',
    );
    await expectRejected(
      _mkGenerationResource(
        connectionGeneration: 2,
        receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 0)],
      ),
      'connection generation mismatch',
    );
    await expectRejected(
      _mkGenerationResource(
        receivers: List<RTCMediaKeyReceiver>.generate(
          65,
          (int i) => _mkGenerationReceiver(i.toRadixString(16).padLeft(32, '0'), 0),
        ),
      ),
      'more than 64 receivers',
    );
    await expectRejected(
      RTCMediaKeysResource(
        connectionId: _mkConnectionId,
        connectionGeneration: 1,
        mediaEncryption: 'e2ee',
        rootVersion: 'v1',
        issuedAt: '2026-12-08T12:00:10Z',
        expiresAt: '2026-12-08T12:05:00Z',
        receivers: <RTCMediaKeyReceiver>[
          RTCMediaKeyReceiver(publisherIdentity: _mkReceiverA, keys: <RTCMediaKeyEntry>[legacyEntry]),
        ],
      ),
      'legacy response window longer than 60 s',
    );
    await expectRejected(
      _mkGenerationResource(
        keyModel: null,
        receivers: <RTCMediaKeyReceiver>[
          RTCMediaKeyReceiver(publisherIdentity: _mkReceiverA, keys: <RTCMediaKeyEntry>[legacyEntry]),
        ],
      ),
      'legacy response without its window end',
    );
  });

  await _runTest('OneSayMediaKeyController legacy epochs: receivers, then sender epochs with the current one last', () async {
    const String issuedAt = '2026-12-08T12:00:10Z';
    final int current = DateTime.parse(issuedAt).millisecondsSinceEpoch ~/ 30000;
    String at(int epoch) => DateTime.fromMillisecondsSinceEpoch(epoch * 30000, isUtc: true).toIso8601String();
    RTCMediaKeyEntry entry(int epoch, int fill) => RTCMediaKeyEntry(
          epoch: epoch,
          keyIndex: epoch % 16,
          startsAt: at(epoch),
          endsAt: at(epoch + 1),
          key: _mkKey(fill),
        );
    final _RecordingKeySink sink = _RecordingKeySink();
    final OneSayMediaKeyController controller = _mkController(
      sink: sink,
      read: () async => RTCMediaKeysResource(
        connectionId: _mkConnectionId,
        connectionGeneration: 1,
        mediaEncryption: 'e2ee',
        rootVersion: 'v1',
        issuedAt: issuedAt,
        expiresAt: '2026-12-08T12:01:00Z',
        sender: RTCMediaKeySender(
          publisherIdentity: _mkSender,
          keys: <RTCMediaKeyEntry>[entry(current, 0x11), entry(current + 1, 0x12)],
        ),
        receivers: <RTCMediaKeyReceiver>[
          RTCMediaKeyReceiver(publisherIdentity: _mkReceiverA, keys: <RTCMediaKeyEntry>[entry(current, 0x33)]),
        ],
      ),
    );
    await controller.refresh();
    final int currentIndex = current % 16;
    final int nextIndex = (current + 1) % 16;
    _expectEqual(
      sink.calls.join(','),
      'install:$_mkReceiverA:$currentIndex,install:$_mkSender:$nextIndex,'
          'install:$_mkSender:$currentIndex,activate:$_mkSender:$currentIndex',
      'legacy receivers first, sender epochs reversed (current last), activation = current epoch index',
    );
    _expect(sink.installed[2].$3.every((int b) => b == 0x11), 'current sender epoch material intact');
    _expectEqual(controller.activeSenderKeyIndex, currentIndex, 'legacy active sender index');
    controller.dispose();
  });

  await _runTest('OneSayMediaKeyController records the sender only after activation: a failed activation installs and activates again', () async {
    int activations = 0;
    final _RecordingKeySink sink = _RecordingKeySink(
      onActivateHook: (String _, int __) async {
        activations += 1;
        if (activations == 1) {
          throw OneSayError(
            code: OneSayErrorCode.resourceStateInvalid,
            rawCode: OneSayErrorCode.resourceStateInvalid.wireCode,
            message: 'RTC media key index could not be activated.',
            type: 'sdk.rtc_encryption',
            isRetryable: false,
          );
        }
      },
    );
    int reads = 0;
    final OneSayMediaKeyController controller = _mkController(
      sink: sink,
      read: () async {
        reads += 1;
        return _mkGenerationResource(
          sender: _mkGenerationSender(_mkSender, 2),
          receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 0)],
        );
      },
    );

    final OneSayError failed = await _expectThrowsAsync<OneSayError>(
      () => controller.refresh(),
      'a failed sender activation fails the join-time refresh',
    );
    _expectEqual(failed.type, 'sdk.rtc_encryption', 'failed activation error type');
    _expect(!failed.isRetryable, 'failed activation is not retryable');
    _expectEqual(
      sink.calls.join(','),
      'install:$_mkReceiverA:0,install:$_mkSender:2,activate:$_mkSender:2',
      'first refresh installs the receiver and the sender, then the activation fails',
    );
    _expectEqual(controller.activeSenderKeyIndex, null, 'no active sender index after a failed activation');

    // The same response again: the receiver stays recorded, the sender is installed and activated again.
    await controller.refresh();
    _expectEqual(reads, 2, 'second refresh read once');
    _expectEqual(
      sink.calls.sublist(3).join(','),
      'install:$_mkSender:2,activate:$_mkSender:2',
      'next refresh re-installs and re-activates the sender only',
    );
    _expectEqual(controller.activeSenderKeyIndex, 2, 'active sender index after the successful activation');

    // Once the activation succeeded, an unchanged response installs nothing.
    await controller.refresh();
    _expectEqual(sink.calls.length, 5, 'recorded sender is not installed again');
    controller.dispose();

    // Non-OneSayError exceptions from a custom sink map to non-retryable sdk.rtc_encryption with fixed text.
    final String sampleB64 = _mkKey(0x22);
    final _RecordingKeySink rawInstallSink = _RecordingKeySink(
      onInstallHook: (String _, int __) async => throw StateError('raw install boom $sampleB64'),
    );
    final _FakeOneShotTimers rawTimers = _FakeOneShotTimers();
    final List<OneSayError> rawFailures = <OneSayError>[];
    final OneSayMediaKeyController rawInstallController = _mkController(
      sink: rawInstallSink,
      timers: rawTimers,
      onFailed: rawFailures.add,
      read: () async => _mkGenerationResource(
        sender: _mkGenerationSender(_mkSender, 2),
        receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 0)],
      ),
    );
    final OneSayError installErr = await _expectThrowsAsync<OneSayError>(
      () => rawInstallController.refresh(),
      'raw sink install error maps to OneSayError',
    );
    _expectEqual(installErr.type, 'sdk.rtc_encryption', 'raw install error type');
    _expect(!installErr.isRetryable, 'raw install error is non-retryable');
    _expect(!installErr.message.contains(sampleB64.substring(0, 8)), 'raw install error leaks no text');
    rawInstallController.onReconnected();
    await _settle();
    _expect(rawTimers.entries.isEmpty, 'raw sink error does not retry in background');
    _expectEqual(rawFailures.length, 1, 'raw sink error reported once in background');
    _expect(!rawFailures.single.isRetryable, 'reported raw sink error is non-retryable');
    rawInstallController.dispose();

    int rawActivations = 0;
    final _RecordingKeySink rawActivateSink = _RecordingKeySink(
      onActivateHook: (String _, int __) async {
        rawActivations += 1;
        if (rawActivations == 1) throw StateError('raw activate boom $sampleB64');
      },
    );
    final OneSayMediaKeyController rawActivateController = _mkController(
      sink: rawActivateSink,
      read: () async => _mkGenerationResource(
        sender: _mkGenerationSender(_mkSender, 2),
        receivers: <RTCMediaKeyReceiver>[_mkGenerationReceiver(_mkReceiverA, 0)],
      ),
    );
    final OneSayError actErr = await _expectThrowsAsync<OneSayError>(
      () => rawActivateController.refresh(),
      'raw sink activation error maps to OneSayError',
    );
    _expectEqual(actErr.type, 'sdk.rtc_encryption', 'raw activation error type');
    _expect(!actErr.isRetryable, 'raw activation error is non-retryable');
    _expect(!actErr.message.contains(sampleB64.substring(0, 8)), 'raw activation error leaks no text');
    _expectEqual(rawActivateController.activeSenderKeyIndex, null, 'sender unrecorded after raw activation error');
    await rawActivateController.refresh();
    _expectEqual(rawActivateController.activeSenderKeyIndex, 2, 'next refresh retries sender install and activation');
    rawActivateController.dispose();
  });

  await _runTest('OneSayMediaKeyController rotation notices: one read for a newer generation, zero reads otherwise', () async {
    final _RecordingKeySink sink = _RecordingKeySink();
    final _FakeOneShotTimers timers = _FakeOneShotTimers();
    int reads = 0;
    int receiverBGeneration = 5;
    final OneSayMediaKeyController controller = _mkController(
      sink: sink,
      timers: timers,
      localIdentity: () => _mkSender,
      read: () async {
        reads += 1;
        return _mkGenerationResource(
          sender: _mkGenerationSender(_mkSender, 2),
          receivers: <RTCMediaKeyReceiver>[
            _mkGenerationReceiver(_mkReceiverA, 0),
            _mkGenerationReceiver(_mkReceiverB, receiverBGeneration),
          ],
        );
      },
    );
    await controller.refresh();
    _expectEqual(reads, 1, 'join-time read');

    receiverBGeneration = 9;
    controller.onRotationNotice(_mkNotice(_mkNoticeJson()));
    await _settle();
    _expectEqual(reads, 2, 'a valid notice with a newer generation triggers exactly one read');
    _expectEqual(
      sink.calls.sublist(4).join(','),
      'install:$_mkReceiverB:9,install:$_mkSender:2,activate:$_mkSender:2',
      'notice read installs the rotated receiver key',
    );

    final Map<String, Uint8List> ignored = <String, Uint8List>{
      'same generation again': _mkNotice(_mkNoticeJson()),
      'stale generation': _mkNotice(_mkNoticeJson(generation: 3)),
      'wrong room': _mkNotice(_mkNoticeJson(generation: 10, roomId: 'room_other')),
      'bad JSON': _mkNotice('{"v":1,'),
      'JSON array': _mkNotice('[1,2,3]'),
      'extra key': _mkNotice(
        jsonEncode(<String, Object?>{
          'v': 1,
          'room_id': _mkRoomId,
          'publisher_identity': _mkReceiverB,
          'key_generation': 10,
          'reason': 'publisher_joined',
          'extra': true,
        }),
      ),
      'missing key': _mkNotice(
        jsonEncode(<String, Object?>{
          'v': 1,
          'room_id': _mkRoomId,
          'publisher_identity': _mkReceiverB,
          'key_generation': 10,
        }),
      ),
      'duplicate key': _mkNotice(
        '{"v":1,"v":1,"room_id":"$_mkRoomId","publisher_identity":"$_mkReceiverB",'
        '"key_generation":10,"reason":"publisher_joined"}',
      ),
      'bool generation': _mkNotice(_mkNoticeJson(generation: true)),
      'float generation': _mkNotice(
        '{"v":1,"room_id":"$_mkRoomId","publisher_identity":"$_mkReceiverB",'
        '"key_generation":10.5,"reason":"publisher_joined"}',
      ),
      'string generation': _mkNotice(_mkNoticeJson(generation: '10')),
      'negative generation': _mkNotice(_mkNoticeJson(generation: -1)),
      'generation above 2^53 - 1': _mkNotice(_mkNoticeJson(generation: 9007199254740992)),
      'bad reason': _mkNotice(_mkNoticeJson(generation: 10, reason: 'rotate')),
      'version 2': _mkNotice(
        '{"v":2,"room_id":"$_mkRoomId","publisher_identity":"$_mkReceiverB",'
        '"key_generation":10,"reason":"publisher_joined"}',
      ),
      'uppercase identity': _mkNotice(_mkNoticeJson(generation: 10, identity: _mkReceiverB.toUpperCase())),
      'empty payload': Uint8List(0),
      'over 512 bytes': Uint8List(513)..fillRange(0, 513, 0x20),
      'invalid UTF-8': Uint8List.fromList(<int>[0x7b, 0xff, 0x7d]),
    };
    for (final MapEntry<String, Uint8List> item in ignored.entries) {
      controller.onRotationNotice(item.value);
      await _settle();
      _expectEqual(reads, 2, 'notice ignored without a read: ${item.key}');
    }

    // Self-healing: a known peer subscribing reads nothing; an unknown valid publisher or an
    // encryption error reads once; a second no-progress self-heal waits for a one-shot backoff.
    controller.onTrackSubscribed(_mkReceiverA);
    controller.onTrackSubscribed('not-a-livekit-identity');
    await _settle();
    _expectEqual(reads, 2, 'known peer / invalid identity: no read');
    controller.onTrackSubscribed('cccccccccccccccccccccccccccccccc');
    await _settle();
    _expectEqual(reads, 3, 'unknown publisher: one self-heal read');
    controller.onEncryptionError(_mkReceiverA);
    await _settle();
    _expectEqual(reads, 3, 'no-progress self-heal backs off instead of reading at once');
    _expectEqual(timers.startedSeconds.join(','), '1', 'one 1 s one-shot self-heal backoff');
    _expect(timers.fireNext(), 'backoff timer fired');
    await _settle();
    _expectEqual(reads, 4, 'self-heal read after the one-shot backoff');
    _expectEqual(timers.pendingCount, 0, 'no timer left pending');

    // Reconnect reads again at once and resets the budgets.
    controller.onReconnected();
    await _settle();
    _expectEqual(reads, 5, 'reconnect reads once');

    controller.dispose();
    controller.onRotationNotice(_mkNotice(_mkNoticeJson(generation: 20)));
    controller.onReconnected();
    controller.onEncryptionError();
    await _settle();
    _expectEqual(reads, 5, 'disposed controller reads nothing');
  });

  await _runTest('OneSayMediaKeyController one-shot backoff 1, 2, 4, 8, 16 s, then one failure report', () async {
    final _FakeOneShotTimers timers = _FakeOneShotTimers();
    final List<OneSayError> failures = <OneSayError>[];
    final _RecordingKeySink sink = _RecordingKeySink();
    int reads = 0;
    final OneSayMediaKeyController controller = _mkController(
      sink: sink,
      timers: timers,
      onFailed: failures.add,
      read: () async {
        reads += 1;
        throw OneSayError.networkUnavailable('Control unavailable');
      },
    );
    final OneSayError joinError = await _expectThrowsAsync<OneSayError>(
      () => controller.refresh(),
      'join-time read failure throws',
    );
    _expectEqual(joinError.type, 'sdk.network', 'join-time error propagated');
    _expect(timers.entries.isEmpty, 'a failed refresh() schedules nothing');

    controller.onReconnected();
    await _settle();
    for (int retry = 0; retry < 5; retry++) {
      _expectEqual(timers.pendingCount, 1, 'one one-shot retry pending (retry $retry)');
      _expect(timers.fireNext(), 'retry $retry fired');
      await _settle();
    }
    _expectEqual(timers.startedSeconds.join(','), '1,2,4,8,16', 'backoff delays');
    _expectEqual(reads, 7, 'join read + reconnect read + 5 retries');
    _expectEqual(failures.length, 1, 'failure reported once after the backoff is exhausted');
    _expectEqual(timers.pendingCount, 0, 'nothing scheduled after the report');
    _expect(sink.calls.isEmpty, 'nothing installed');

    final _FakeOneShotTimers deniedTimers = _FakeOneShotTimers();
    final List<OneSayError> deniedFailures = <OneSayError>[];
    int deniedReads = 0;
    final OneSayMediaKeyController denied = _mkController(
      sink: _RecordingKeySink(),
      timers: deniedTimers,
      onFailed: deniedFailures.add,
      read: () async {
        deniedReads += 1;
        throw OneSayError.responseInvalid('denied', type: 'sdk.rtc_encryption');
      },
    );
    denied.onReconnected();
    await _settle();
    _expectEqual(deniedReads, 1, 'non-retryable failure is not retried');
    _expectEqual(deniedFailures.length, 1, 'non-retryable failure reported once');
    _expect(deniedTimers.entries.isEmpty, 'non-retryable failure schedules nothing');
    controller.dispose();
    denied.dispose();
  });

  await _runTest('OneSayMediaKeyController server-origin rotation notice filter', () {
    final Uint8List payload = _mkNotice(_mkNoticeJson());
    _expect(
      OneSayMediaKeyController.isServerRotationNotice(
        participantPresent: false,
        reliable: true,
        topic: OneSayMediaKeyController.rotationTopic,
        payload: payload,
      ),
      'server-origin reliable notice accepted',
    );
    _expect(
      OneSayMediaKeyController.isServerRotationNotice(
        participantPresent: false,
        reliable: null,
        topic: 'onesay.e2ee.rotate',
        payload: payload,
      ),
      'notice accepted when the SDK does not expose the packet kind',
    );
    _expect(
      !OneSayMediaKeyController.isServerRotationNotice(
        participantPresent: true,
        reliable: true,
        topic: OneSayMediaKeyController.rotationTopic,
        payload: payload,
      ),
      'peer-origin packet rejected',
    );
    _expect(
      !OneSayMediaKeyController.isServerRotationNotice(
        participantPresent: false,
        reliable: false,
        topic: OneSayMediaKeyController.rotationTopic,
        payload: payload,
      ),
      'lossy packet rejected',
    );
    for (final String? topic in <String?>[null, 'onesay.e2ee.rotate.v2', 'chat']) {
      _expect(
        !OneSayMediaKeyController.isServerRotationNotice(
          participantPresent: false,
          reliable: true,
          topic: topic,
          payload: payload,
        ),
        'other topic rejected: $topic',
      );
    }
    _expect(
      !OneSayMediaKeyController.isServerRotationNotice(
        participantPresent: false,
        reliable: true,
        topic: OneSayMediaKeyController.rotationTopic,
        payload: const <int>[],
      ),
      'empty payload rejected',
    );
    _expect(
      !OneSayMediaKeyController.isServerRotationNotice(
        participantPresent: false,
        reliable: true,
        topic: OneSayMediaKeyController.rotationTopic,
        payload: Uint8List(513),
      ),
      'payload over 512 bytes rejected',
    );
    _expectEqual(OneSayMediaKeyController.ringSize, 16, 'ring size');
    _expectEqual(OneSayMediaKeyController.maxBackoffRetries, 5, 'max retries');
    _expectEqual(OneSayMediaKeyController.maxReceivers, 64, 'max receivers');
    _expectEqual(OneSayMediaKeyController.maxRotationNoticeBytes, 512, 'max notice bytes');
    _expectEqual(
      OneSayMediaKeyController.backoffDelays.map((Duration d) => d.inSeconds).join(','),
      '1,2,4,8,16,30',
      'backoff table',
    );
  });

  await _runTest('DartIoOneSayTransport real loopback HttpServer E2E (JSON roundtrip, 64 KiB cap, 302 refusal & cancellation)', () async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final String baseUrl = 'http://127.0.0.1:${server.port}';
    final String validJwt = _makeTestJwt(<String, Object?>{'sub': 'loopback-guest'});

    server.listen((HttpRequest req) async {
      final String path = req.uri.path;
      if (path == '/v1/agent-calls/join') {
        if (req.headers.value('Idempotency-Key') == 'oversized-64k-test') {
          req.response.statusCode = 200;
          req.response.headers.set('X-OneSay-Request-ID', 'req_oversized_64k');
          req.response.add(Uint8List(OneSayResponseLimits.rtcAndGuestMaxBytes + 128)..fillRange(0, OneSayResponseLimits.rtcAndGuestMaxBytes + 128, 0x41));
          await req.response.close();
          return;
        }
        if (req.headers.value('Idempotency-Key') == 'redirect-test-key') {
          req.response.statusCode = 302;
          req.response.headers.set('Location', 'https://redirect.example.invalid/steal');
          await req.response.close();
          return;
        }
        if (req.headers.value('Idempotency-Key') == 'slow00000001') {
          await Future<void>.delayed(const Duration(seconds: 5));
          try {
            req.response.statusCode = 200;
            req.response.write('{}');
            await req.response.close();
          } on Object {
            // Expected when client aborts connection on cancel.
          }
          return;
        }
        if (req.headers.value('Idempotency-Key') == 'stalledbody01' ||
            req.headers.value('Idempotency-Key') == 'stalledbody02') {
          // Flush HTTP 200 headers and a partial JSON prefix, then stall the body stream.
          req.response.statusCode = 200;
          req.response.bufferOutput = false;
          req.response.headers.set('Content-Type', 'application/json');
          req.response.headers.set('X-OneSay-Request-ID', 'req_stalled_body');
          req.response.write('{"data":');
          await req.response.flush();
          await Future<void>.delayed(const Duration(seconds: 10));
          try {
            await req.response.close();
          } on Object {
            // Expected when client aborts the stalled body stream.
          }
          return;
        }
        req.response.statusCode = 200;
        req.response.headers.set('Content-Type', 'application/json');
        req.response.headers.set('X-OneSay-Request-ID', 'req_loopback_ok');
        req.response.add(_makeGuestJoinResponseBytes(token: validJwt, rejoinSecret: 'z' * 43));
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });

    final DartIoOneSayTransport transport = DartIoOneSayTransport();
    try {
      final OneSayEnvironment env = OneSayEnvironment.custom(baseUrl);
      final OneSayControlClient client = OneSayControlClient.anonymous(
        environment: env,
        transport: transport,
      );

      // 1. Live loopback guest join succeeds and preserves X-OneSay-Request-ID.
      final OneSayResponse<AgentCallJoinResource> joined = await client.joinAgentCall(
        AgentCallJoinRequest(joinSecret: 'a' * 43, displayName: 'Loopback'),
        idempotencyKey: 'loopback-ok-0001',
      );
      _expectEqual(joined.requestId, 'req_loopback_ok', 'loopback requestId');
      _expectEqual(joined.value.connectionMaterial.accessToken, validJwt, 'loopback jwt');

      // 2. Oversized > 64 KiB response aborted with sdk.response_too_large.
      final OneSayError tooLarge = await _expectThrowsAsync<OneSayError>(
        () => client.joinAgentCall(
          AgentCallJoinRequest(joinSecret: 'a' * 43, displayName: 'Loopback'),
          idempotencyKey: 'oversized-64k-test',
        ),
        'oversized loopback response rejected',
      );
      _expectEqual(tooLarge.type, 'sdk.response_too_large', 'response_too_large');
      _expectEqual(tooLarge.requestId, 'req_oversized_64k', 'oversized requestId preserved');

      // 3. HTTP 302 redirect is refused (not followed).
      final OneSayError redirectErr = await _expectThrowsAsync<OneSayError>(
        () => client.joinAgentCall(
          AgentCallJoinRequest(joinSecret: 'a' * 43, displayName: 'Loopback'),
          idempotencyKey: 'redirect-test-key',
        ),
        '302 redirect refused',
      );
      _expectEqual(redirectErr.httpStatus, 302, '302 returned directly without following');

      // 4. Cooperative cancellation via OneSayCancelToken aborts slow loopback request promptly.
      final OneSayCancelToken cancelToken = OneSayCancelToken();
      final Stopwatch sw = Stopwatch()..start();
      Timer(const Duration(milliseconds: 100), cancelToken.cancel);
      final OneSayError cancelErr = await _expectThrowsAsync<OneSayError>(
        () => client.joinAgentCall(
          AgentCallJoinRequest(joinSecret: 'a' * 43, displayName: 'Loopback'),
          idempotencyKey: 'slow00000001',
          cancelToken: cancelToken,
        ),
        'slow request cancelled promptly',
      );
      sw.stop();
      _expectEqual(cancelErr.type, 'sdk.request_cancelled', 'cancelled type');
      _expect(sw.elapsedMilliseconds < 2500, 'cancelled promptly (${sw.elapsedMilliseconds}ms)');

      // 5. Post-header stalled body stream MUST time out promptly without deadlocking.
      final Stopwatch swBodyTimeout = Stopwatch()..start();
      final OneSayError bodyTimeoutErr = await _expectThrowsAsync<OneSayError>(
        () => client.joinAgentCall(
          AgentCallJoinRequest(joinSecret: 'a' * 43, displayName: 'Loopback'),
          idempotencyKey: 'stalledbody01',
          timeout: const Duration(milliseconds: 250),
        ),
        'stalled body stream times out promptly',
      );
      swBodyTimeout.stop();
      _expectEqual(bodyTimeoutErr.type, 'sdk.network', 'stalled body timeout type');
      _expectEqual(
        bodyTimeoutErr.code,
        OneSayErrorCode.clientNetworkUnavailable,
        'stalled body timeout code',
      );
      _expect(bodyTimeoutErr.isRetryable, 'stalled body timeout retryable');
      _expectEqual(bodyTimeoutErr.requestId, 'req_stalled_body', 'stalled body requestId preserved');
      _expect(
        swBodyTimeout.elapsedMilliseconds < 2500,
        'stalled body timed out promptly (${swBodyTimeout.elapsedMilliseconds}ms)',
      );

      // 6. Post-header stalled body stream MUST abort promptly on cancelToken.cancel() without deadlocking.
      final OneSayCancelToken bodyCancelToken = OneSayCancelToken();
      final Stopwatch swBodyCancel = Stopwatch()..start();
      Timer(const Duration(milliseconds: 150), bodyCancelToken.cancel);
      final OneSayError bodyCancelErr = await _expectThrowsAsync<OneSayError>(
        () => client.joinAgentCall(
          AgentCallJoinRequest(joinSecret: 'a' * 43, displayName: 'Loopback'),
          idempotencyKey: 'stalledbody02',
          timeout: const Duration(seconds: 10),
          cancelToken: bodyCancelToken,
        ),
        'stalled body stream cancelled promptly',
      );
      swBodyCancel.stop();
      _expectEqual(bodyCancelErr.type, 'sdk.request_cancelled', 'stalled body cancel type');
      _expectEqual(bodyCancelErr.requestId, 'req_stalled_body', 'stalled body cancel requestId preserved');
      _expect(
        swBodyCancel.elapsedMilliseconds < 2500,
        'stalled body cancelled promptly (${swBodyCancel.elapsedMilliseconds}ms)',
      );
    } finally {
      transport.close(force: true);
      await server.close(force: true);
    }
  });

  stdout.writeln('ONESAY_CORE_VERIFICATION_PASS tests=$_passedTests');
}
