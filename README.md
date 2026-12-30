<picture><source media="(prefers-color-scheme: dark) and (max-width: 600px)" srcset="assets/banner-dark-640.png"><source media="(prefers-color-scheme: light) and (max-width: 600px)" srcset="assets/banner-light-640.png"><source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark-1280.png"><img alt="OneSay Flutter SDK: realtime voice for Flutter and Dart apps" src="assets/banner-light-1280.png" width="100%"></picture>

# OneSay Flutter SDK

Add OneSay realtime voice and hardware companion workflows to Flutter and Dart applications: deterministic OpenAPI-generated Control API contracts, pre-join `TokenSource` composition with unmodified upstream LiveKit `livekit_client` `Room` and `Session`, visitor content consent, and RFC 8628 hardware pairing in Dart 3.

**Preview** · Dart 3.4+ / Flutter 3.27+ · iOS, Android, macOS, Windows, Linux, Web · [English](README.md) | [简体中文](README.zh-CN.md)

> APIs may change while this SDK is in preview.

## Features

| Capability | Summary |
| --- | --- |
| LiveKit `TokenSource` bridge | `OneSayTokenSource` implements upstream `TokenSourceConfigurable` and plugs directly into stock `livekit_client` `Room` and `Session` without wrapping or hiding native media APIs |
| Pre-join admission modes | Guest call links (`POST /v1/agent-calls/join` with in-memory `rejoin_secret` rotation), authenticated Room admission (`POST /v1/rtc/connections` with HTTP 202 preparation retry), and device-initiated calls (`POST /v1/devices/{deviceId}/agent-calls`) |
| Stock native audio ownership | Unmodified `livekit_client` (via `flutter_webrtc`) owns iOS `AVAudioSession` and Android `AudioManager` voice routing and hardware acoustic echo cancellation |
| Visitor content consent | Monotonic `(state, epoch)` `OneSayConsentStateMachine` (`Stream`), non-intrusive `EventsListener<RoomEvent>` observer (`OneSayConsentObserver`), and direct-seat grant and withdraw helpers |
| Opt-in E2EE media keys | `OneSayMediaKeyController` and `OneSayE2eeKeyProvider` install OneSay media keys into upstream `BaseKeyProvider` (HKDF frame keys, the same as the JavaScript SDK) and media-only `E2EEOptions`: fetched once at join, refreshed on server rotation notices over LiveKit data, on reconnect, and by bounded self-healing after an E2EE failure or a track without a key; no polling |
| Hardware companion pairing | RFC 8628 QR URL parser with duplicate-code rejection and Crockford Base32 normalization (`OneSayHardwarePairing`), `lookupDevicePairing`, `claimDevicePairing`, and `listMyDevices` |
| Zero-dependency pure Dart core | `packages/onesay_core` uses Dart standard libraries only (pure-Dart RFC 6234 SHA-256, RFC 2104 HMAC-SHA256, RFC 5869 HKDF-SHA256, bounded `DartIoOneSayTransport`), passing `dart analyze --fatal-infos --fatal-warnings` and conformance tests offline |

## Architecture

| Package | Runtime | Purpose |
| --- | --- | --- |
| `packages/onesay_core` | Pure Dart 3 (zero external dependencies) | Generated OpenAPI 3.1 operation specs and immutable DTOs, `OneSayControlClient`, bounded `DartIoOneSayTransport` (`1 MiB` Control / `64 KiB` RTC & Guest), `OneSayCrypto` (SHA-256 / HMAC-SHA256 / HKDF-SHA256), `OneSayCanonicalJson`, `OneSayConsentDigest`, `OneSayIdempotency`, `OneSayError`, `OneSayHardwarePairing`, `OneSayTokenSourceCore`, `OneSayConsentStateMachine`, `OneSayMediaKeyController`, and `fetchCallEndReason` |
| `packages/onesay_flutter` | Flutter (`livekit_client: ^2.9.0`) | Thin bridge implementing upstream `TokenSourceConfigurable` (`OneSayTokenSource`), non-intrusive `EventsListener<RoomEvent>` (`OneSayConsentObserver`), and `BaseKeyProvider` / `E2EEOptions` wiring (`OneSayE2eeKeyProvider`) against unmodified [`livekit/client-sdk-flutter`](https://github.com/livekit/client-sdk-flutter) |
| `examples/agent_starter_flutter` | Flutter Material App | Reference app combining stock `livekit_client` `Room`, `OneSayTokenSource`, `OneSayConsentObserver`, visitor content consent controls, and RFC 8628 hardware pairing |

## Requirements

- **Dart 3.4 or later** for `packages/onesay_core` (zero external Pub dependencies; runs anywhere the Dart SDK runs).
- **Flutter 3.27 or later** (Dart 3.6 or later) for `packages/onesay_flutter` and `examples/agent_starter_flutter`.
- **Upstream LiveKit Flutter SDK:** `packages/onesay_flutter` depends on [`livekit/client-sdk-flutter`](https://github.com/livekit/client-sdk-flutter) (`livekit_client: ^2.9.0`).
- **OneSay account and project.** Defaults to `OneSayEnvironment.production` (`https://api.onesay.com`). Pass `OneSayEnvironment.custom(baseUrl)` to target another regional node; realtime SFU URLs come dynamically from pre-join admission.

## Installation

Add the Git dependency in your Flutter app's `pubspec.yaml` pinned to tag `v0.2.1`:

```yaml
dependencies:
  livekit_client: ^2.9.0
  onesay_flutter:
    git:
      url: https://github.com/OneSay-AI/onesay-flutter-sdk.git
      ref: v0.2.1
      path: packages/onesay_flutter
```

For pure Dart (CLI or backend/tooling) projects that only need the Control API client and pre-join token source core without Flutter:

```yaml
dependencies:
  onesay_core:
    git:
      url: https://github.com/OneSay-AI/onesay-flutter-sdk.git
      ref: v0.2.1
      path: packages/onesay_core
```

## Quick start

### Guest AI Agent call with stock LiveKit `Room`

```dart
import 'package:livekit_client/livekit_client.dart';
import 'package:onesay_flutter/onesay_flutter.dart';

final OneSayConsentStateMachine consentSm = OneSayConsentStateMachine();
final OneSayTokenSource tokenSource = OneSayTokenSource.guest(
  environment: OneSayEnvironment.production,
  joinSecret: joinSecret,
  displayName: 'Flutter Visitor',
  consentStateMachine: consentSm,
);

final OneSayTokenResponse credentials = await tokenSource.fetchCredentials();
final Room room = Room();
final OneSayConsentObserver observer = OneSayConsentObserver.fromTokenSource(
  stateMachine: consentSm,
  tokenSource: tokenSource,
);
await observer.attach(room);

await room.connect(credentials.serverUrl, credentials.participantToken);
await room.localParticipant?.setMicrophoneEnabled(true);

// On hangup, clear in-memory seat secrets and create a fresh token source for the next call:
await observer.detach();
await room.disconnect();
await room.dispose();
tokenSource.clearSecrets();
await consentSm.dispose();
```

### Hardware companion QR pairing (RFC 8628)

```dart
import 'package:onesay_core/onesay_core.dart';

final ParsedPairingQrCode parsed = OneSayHardwarePairing.parsePairingQrUrl(scannedUrl);
final OneSayControlClient client = OneSayControlClient.withTokenProvider(
  environment: OneSayEnvironment.production,
  tokenProvider: fetchShortLivedUserBearerToken,
);

final OneSayResponse<DevicePairingLookupResource> lookup =
    await client.lookupDevicePairing(parsed.userCode);
final OneSayResponse<DevicePairingClaimResource> claimed =
    await client.claimDevicePairing(
  DevicePairingConfirmRequest(
    userCode: parsed.userCode,
    workspaceMode: 'personal_default',
  ),
);
final OneSayResponse<List<MyDeviceSummary>> devices = await client.listMyDevices();
client.close();
```

Key notes:

- **Default environment:** Omitting `environment` (or passing `OneSayEnvironment.production`) targets `https://api.onesay.com`. Use `OneSayEnvironment.custom(baseUrl)` for another regional node.
- **Short-lived tokens only:** Client apps must never embed `osp_*` server API keys. `OneSayControlClient` rejects `osp_*` values both at construction time and whenever returned by `tokenProvider`.
- **Server-authoritative JWT expiry:** The SDK never compares JWT `exp` claims against the local device wall clock, avoiding false failures under clock skew.
- **Audio ownership:** Never install `audio_session` or mutate native `AVAudioSession` / Android `AudioManager` modes directly in voice apps; unmodified `livekit_client` owns native audio routing and hardware AEC.

For a full walkthrough including iOS/Android permissions, visitor content consent, and opt-in E2EE key delivery, see the [Quickstart](docs/QUICKSTART.md).

## Verification scope

- `packages/onesay_core` (Control client, pure-Dart SHA-256 / HMAC-SHA256 / HKDF-SHA256, canonical JSON & Consent digests, RFC 8628 hardware pairing, `OneSayTokenSourceCore`, `OneSayConsentStateMachine`, `OneSayMediaKeyController`, loopback `HttpServer` transport tests, and conformance vectors) passes `dart analyze --fatal-infos --fatal-warnings` (`No issues found!`) and `dart run packages/onesay_core/tool/verify_conformance.dart` under Dart 3.
- Flutter-target linking of `packages/onesay_flutter` against `livekit_client: ^2.9.0` and `examples/agent_starter_flutter` requires the Flutter SDK (`flutter pub get` / `flutter test`) and physical iOS/Android devices for end-to-end microphone permission and hardware AEC verification.

## Examples

| Example | Shows |
| --- | --- |
| [`examples/agent_starter_flutter`](examples/agent_starter_flutter/README.md) | Complete Flutter Material app combining stock `livekit_client` `Room`, `OneSayTokenSource`, `OneSayConsentObserver`, visitor content consent controls, platform permissions, and RFC 8628 hardware companion QR pairing |

## Documentation

- [Quickstart: AI Agent call and hardware pairing in Flutter](docs/QUICKSTART.md)
- [Flutter starter example](examples/agent_starter_flutter/README.md)
- [OneSay Developer Portal & API Reference](https://developers.onesay.com)
- [Changelog](CHANGELOG.md)

## Security

Assume the SDK, app bundle, protocols, and any connection material handled on device can be inspected and reproduced by untrusted clients. Client-side checks grant no authority; OneSay enforces all authorization, consent, delegation, and quota checks on the server.

Never embed platform or provider secrets in an application, and never log real credentials.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Contact

- SDK questions: `sdk@onesay.com`
- Security reports: `security@onesay.com` (see [SECURITY.md](SECURITY.md))

## License

OneSay's own source code is licensed under the Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).

Third-party packages retain their own licenses (including `livekit_client` from `livekit/client-sdk-flutter`) and are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
