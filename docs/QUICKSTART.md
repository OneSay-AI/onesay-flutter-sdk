# Quickstart: AI Agent call and hardware pairing in Flutter

[English](QUICKSTART.md) | [简体中文](QUICKSTART.zh-CN.md)

Connect a Flutter app to a OneSay AI Agent voice call using unmodified `livekit_client` `Room`, observe and update visitor content consent, and pair OneSay OS hardware via RFC 8628 QR codes.

## Prerequisites

- Dart 3.4+ for `onesay_core`, and Flutter 3.27+ (Dart 3.6+) for `onesay_flutter`.
- Platform microphone permissions configured (`NSMicrophoneUsageDescription` on iOS; `RECORD_AUDIO`, `INTERNET`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT`, and Android 14+ `FOREGROUND_SERVICE_MICROPHONE` on Android).
- A OneSay account and project. Defaults to `OneSayEnvironment.production` (`https://api.onesay.com`); pass `OneSayEnvironment.custom(baseUrl)` for another regional node.
- For guest AI Agent calls: a 43-character `join_secret` minted by your backend or Agent Call Link.
- For authenticated Room calls and hardware pairing: a short-lived user bearer token returned by your token provider (never an `osp_*` server API key).

## 1. Add the Flutter packages

Add `onesay_flutter` and `livekit_client` in `pubspec.yaml`:

```yaml
dependencies:
  livekit_client: ^2.9.0
  onesay_flutter:
    git:
      url: https://github.com/OneSay-AI/onesay-flutter-sdk.git
      ref: v0.2.1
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

// The visitor's own press sends one request; a failure is shown and never repeated by code.
final Widget allowButton = ElevatedButton(
  onPressed: () async {
    try {
      await tokenSource.grantVisitorConsent(noticeVersion: 'v1');
    } on Object {
      showMessage("We couldn't confirm your choice. Please press again.");
    }
  },
  child: const Text('Allow'),
);
final Widget withdrawButton = ElevatedButton(
  onPressed: () async {
    try {
      await tokenSource.withdrawVisitorConsent();
    } on Object {
      showMessage("We couldn't confirm the withdrawal. Please press again.");
    }
  },
  child: const Text('Withdraw'),
);
```

**Only the visitor's own press gives or withdraws Consent.** Call the grant and withdraw methods only in the handler of that press: never at the join, on a reconnect, on a timer or in the background. One press sends one request. When it fails or no answer arrives, say that it is not confirmed and let the visitor press again; code never repeats it, even when the error is marked retryable. Until then, show Consent as unconfirmed, not as declined: the request may already have taken effect. Show Consent as withdrawn only after the request has succeeded.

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

## 6. Opt-in E2EE media keys

For a connection admitted with media encryption, take `connectionId`, `roomId` and `connectionGeneration` from the admission (`tokenSource.core.lastAdmission`):

```dart
final OneSayE2eeKeyProvider e2ee = await OneSayE2eeKeyProvider.create(
  control: control,
  connectionId: connectionId,
  roomId: roomId,
  connectionGeneration: connectionGeneration,
  onFailed: (OneSayError error) {
    // A background key refresh failed; installed keys stay and the call continues.
  },
);

final Room room = Room(
  // ignore: deprecated_member_use
  roomOptions: RoomOptions(e2eeOptions: e2ee.e2eeOptions), // media only, like the JavaScript SDK
);
e2ee.attachRoom(room);
await e2ee.refresh(); // Join-time keys: throws, and the join fails closed, if they cannot be installed.
await room.connect(credentials.serverUrl, credentials.participantToken);

// After the Room disconnects:
// await e2ee.stop();
```

`RoomOptions.e2eeOptions` encrypts media only, like the JavaScript SDK; upstream's newer `RoomOptions.encryption` also encrypts data packets, which not every OneSay participant can read. Frame keys are derived with HKDF, so they match the JavaScript SDK and the other OneSay SDKs.

Keys are fetched once at join. `attachRoom` listens to the stock `Room` events and fetches keys again only when the server sends a rotation notice (LiveKit data on topic `onesay.e2ee.rotate` with no sender participant), when the Room reconnects, or, with a bounded backoff, after a track E2EE failure or a track from a publisher without a key. There is no polling. Receiver keys are installed before the local sender key, and the sender's key index is then activated, so local tracks published later use it too.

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
