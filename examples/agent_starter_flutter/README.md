# AgentStarterFlutter

Flutter quickstart modeled on [`livekit-examples/agent-starter-flutter`](https://github.com/livekit-examples/agent-starter-flutter) and [`livekit/client-sdk-flutter`](https://github.com/livekit/client-sdk-flutter).

## What This Starter Demonstrates

1. **Direct LiveKit `Room` composition:** Fetches pre-join credentials with `OneSayTokenSource` and connects unmodified `livekit_client` `Room.connect(url, token)` directly with zero media wrappers and zero blanket outer timeouts.
2. **Clean per-call lifecycle:** Calls `tokenSource.clearSecrets()`, detaches `OneSayConsentObserver`, and disposes the stock `Room` on hangup so every new call starts cleanly.
3. **Configurable region/environment:** Defaults to `OneSayEnvironment.production` (`https://api.onesay.com`) and validates optional regional `OneSayEnvironment.custom(baseUrl)` endpoints across both tabs.
4. **Visitor Content Consent:** Attaches `OneSayConsentObserver` via stock `EventsListener<RoomEvent>` (`RoomConnectedEvent`, `RoomReconnectedEvent`, `ParticipantAttributesChanged`) and exposes live grant/withdraw buttons.
5. **RFC 8628 Hardware Companion Pairing:** Parses `/pair?code=...` and `/cloud/pair/?code=...` QR URLs, normalizes 6-character Crockford Base32 codes, and runs `lookupDevicePairing`, `claimDevicePairing`, and `listMyDevices` with zero secret fields exposed to UI state.

## Platform Permissions & Audio Ownership

### Audio Session Ownership (Critical)

Stock `livekit_client` (via `flutter_webrtc`) owns native iOS `AVAudioSession` and Android `AudioManager` voice routing and hardware acoustic echo cancellation (AEC). **Do not** add `audio_session` or mutate `AVAudioSession` / `AudioManager` modes directly in voice call apps.

### iOS (`ios/Runner/Info.plist`)

Add microphone permission and background audio mode:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>OneSay requires microphone access for realtime voice agent calls.</string>
<key>UIBackgroundModes</key>
<array>
  <string>audio</string>
</array>
```

### Android (`android/app/src/main/AndroidManifest.xml`)

Declare network, microphone, Bluetooth, and Android 14+ foreground service permissions:

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" />
```

## Running the Starter

```bash
cd examples/agent_starter_flutter
flutter pub get
flutter run
```
