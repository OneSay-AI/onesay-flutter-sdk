# Quickstart: AI Agent call and hardware pairing in Flutter

[English](QUICKSTART.md) | [简体中文](QUICKSTART.zh-CN.md)

Connect a Flutter app to a OneSay AI Agent voice call using unmodified `livekit_client` `Room`, observe and update visitor content consent, and pair OneSay OS hardware via RFC 8628 QR codes.

## Prerequisites

- Dart 3.4+ and Flutter 3.22+.
- Platform microphone permissions configured (`NSMicrophoneUsageDescription` on iOS; `RECORD_AUDIO`, `INTERNET`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT`, and Android 14+ `FOREGROUND_SERVICE_MICROPHONE` on Android).
- A OneSay account and project. Defaults to `OneSayEnvironment.production` (`https://api.onesay.com`); pass `OneSayEnvironment.custom(baseUrl)` for another regional node.
- For guest AI Agent calls: a 43-character `join_secret` minted by your backend or Agent Call Link.
- For authenticated Room calls and hardware pairing: a short-lived user bearer token returned by your token provider (never an `osp_*` server API key).

## 1. Add the Flutter packages

Add `onesay_flutter` and `livekit_client` in `pubspec.yaml`:

```yaml
dependencies:
  livekit_client: ^2.6.0
  onesay_flutter:
    git:
      url: https://github.com/OneSay-AI/onesay-flutter-sdk.git
      ref: v0.2.0
      path: packages/onesay_flutter
```

## 2. Join a guest AI Agent call

Fetch pre-join credentials via `OneSayTokenSource` and connect stock `livekit_client` `Room` directly:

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
await room.connect(credentials.serverUrl, credentials.participantToken);
await room.localParticipant?.setMicrophoneEnabled(true);
```

`OneSayTokenSource` also implements upstream `TokenSourceConfigurable` (`fetch(TokenRequestOptions)`), so you can pass it straight into LiveKit `Session` or call `toCustomTokenSource()`. All upstream audio, video, data, text/byte stream, and RPC APIs on `Room` remain directly accessible.

## 3. Observe and update visitor content consent

Attach `OneSayConsentObserver` as a non-intrusive `EventsListener<RoomEvent>` on `room`:

```dart
final OneSayConsentObserver observer = OneSayConsentObserver.fromTokenSource(
  stateMachine: consentSm,
  tokenSource: tokenSource,
);
await observer.attach(room);

// Grant or withdraw consent using the active guest token source's in-memory seat secrets:
await tokenSource.grantVisitorConsent(noticeVersion: 'v1');
await tokenSource.withdrawVisitorConsent();
```

## 4. End the call cleanly

Zeroize in-memory seat secrets on hangup and create a fresh `OneSayTokenSource` and `Room` for the next call:

```dart
await observer.detach();
await room.disconnect();
await room.dispose();
tokenSource.clearSecrets();
await consentSm.dispose();
```

## 5. Authenticated Room admission

For authenticated users joining an authorized Room (`POST /v1/rtc/connections`):

```dart
final OneSayControlClient control = OneSayControlClient.withTokenProvider(
  environment: OneSayEnvironment.production,
  tokenProvider: fetchShortLivedUserBearerToken,
);

final OneSayTokenSource tokenSource = OneSayTokenSource.authenticated(
  control: control,
  roomId: roomId,
  appSessionId: appSessionId,
  microphoneSourceId: microphoneSourceId,
);

final OneSayTokenResponse credentials = await tokenSource.fetchCredentials();
final Room room = Room();
await room.connect(credentials.serverUrl, credentials.participantToken);
```

`OneSayTokenSourceCore` automatically retries HTTP `202` Room preparation responses with bounded `:ready-<n>` idempotency keys.

## 6. Opt-in E2EE media key delivery

```dart
final OneSayE2eeKeyProvider e2ee = await OneSayE2eeKeyProvider.create(
  control: control,
  connectionId: connectionId,
  connectionGeneration: connectionGeneration,
);

final Room room = Room(
  roomOptions: RoomOptions(encryption: e2ee.e2eeOptions),
);
e2ee.attachRoom(room);
e2ee.start();
await room.connect(credentials.serverUrl, credentials.participantToken);

// Stop key polling cleanly after Room disconnects:
// e2ee.stop();
```

## 7. Hardware companion QR pairing (RFC 8628)

```dart
final ParsedPairingQrCode parsed = OneSayHardwarePairing.parsePairingQrUrl(scannedUrl);
final OneSayControlClient control = OneSayControlClient.withTokenProvider(
  environment: OneSayEnvironment.production,
  tokenProvider: fetchShortLivedUserBearerToken,
);

final OneSayResponse<DevicePairingLookupResource> preview =
    await control.lookupDevicePairing(parsed.userCode);
final OneSayResponse<DevicePairingClaimResource> claimed =
    await control.claimDevicePairing(
  DevicePairingConfirmRequest(
    userCode: parsed.userCode,
    workspaceMode: 'personal_default',
  ),
);
final OneSayResponse<List<MyDeviceSummary>> devices = await control.listMyDevices();
control.close();
```

## 8. Audio ownership

Never install `audio_session` or configure native iOS `AVAudioSession` / Android `AudioManager` voice routing directly in voice apps; unmodified `livekit_client` owns voice audio routing and hardware AEC automatically.

## Troubleshooting

| Error / symptom | Meaning and action |
| --- | --- |
| `token_invalid` or `authentication_required` | A server `osp_*` credential or missing bearer token was supplied — return a short-lived user token from `tokenProvider` |
| `grant_missing` (403) or `room_closed` (409) | Admission was refused or the Room closed — obtain fresh authorization instead of retrying |
| `pairing_code_invalid` (400) or `pairing_session_expired` (410) | The 6-character pairing code is malformed or expired — restart pairing on the device |
| `device_already_claimed` (409) | The device is already bound to another owner — revoke or unbind it first |
| `OneSayTokenSource` refuses a second call after `clearSecrets()` | Expected — allocate a fresh `OneSayTokenSource` and `Room` for each new call |

## Next

- [Flutter starter app](../examples/agent_starter_flutter/README.md)
- [OneSay Developer Portal & API Reference](https://developers.onesay.com)
- [OneSay Swift SDK](https://github.com/OneSay-AI/onesay-swift-sdk)
- [OneSay Android SDK](https://github.com/OneSay-AI/onesay-android-sdk)
