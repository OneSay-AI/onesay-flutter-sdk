# Changelog

[English](CHANGELOG.md) | [简体中文](CHANGELOG.zh-CN.md)

## 0.2.1 (preview)

### Changed

- **E2EE media keys without polling.** `OneSayMediaKeyController` (in `onesay_core`) replaces `OneSayE2eeKeyPoller`. Keys are fetched once when the call joins (`await e2ee.refresh()` before `room.connect(...)`), then refreshed only on a server rotation notice (LiveKit data on topic `onesay.e2ee.rotate` with no sender participant), a Room reconnect, or bounded self-healing after a track E2EE failure or a track from a publisher without a key. `OneSayE2eeKeyProvider.attachRoom(room)` feeds these from the stock `Room` events, and `OneSayMediaKeyController.isServerRotationNotice` is the server-origin filter. `OneSayE2eeKeyProvider.create` and `withKeyProvider` now take `roomId` and an optional `onFailed` callback; `stop()` and `detachRoom()` return a `Future`. The 15-second poll loop, `start()`, `pollInterval` and `defaultPollInterval`, `OneSayE2eeKeyPollErrorEvent`, time-scheduled sender activation and `deriveMediaSubkey` are removed: keys are installed as issued, and LiveKit derives its frame keys itself. `OneSayCrypto.hkdfSha256` stays available.
- **`livekit_client` floor raised to 2.9.0.** `packages/onesay_flutter` and `examples/agent_starter_flutter` now depend on `livekit_client: ^2.9.0` and declare its toolchain floor, Dart 3.6 and Flutter 3.27. Now that media keys are really installed, older releases are unsafe or incomplete: before 2.8.0, `livekit_client` logs every installed E2EE key in base64 at info level, and before 2.7.0 it emits no `RoomReconnectedEvent` on a resume, so the key read after that reconnect never ran. The earlier Flutter 3.22 requirement could not be met either, because `livekit_client` has required Flutter 3.27 since 2.6.0.
- **E2EE encrypts media only.** Pass `RoomOptions(e2eeOptions: e2ee.e2eeOptions)` instead of `RoomOptions(encryption: ...)`. `e2eeOptions` encrypts media only, like the JavaScript SDK; `encryption` also encrypts data packets, which not every OneSay participant can read. Upstream marks `e2eeOptions` deprecated, so the samples add `// ignore: deprecated_member_use`.
- **New direct dependency `flutter_webrtc`.** `onesay_flutter` depends on `flutter_webrtc: '>=1.5.2 <2.0.0'`, the WebRTC package that `livekit_client` itself pins (1.5.2 for `livekit_client` 2.9.0), to select HKDF in its `KeyProviderOptions`.
- **`DevicePairingStartRequest.gatewayHost` is now optional (`String?`).** `gatewayHost` is no longer a required constructor parameter, and optional `applicationType` is added.
- **Generated OpenAPI spec and models updated for Contract Protocols 5–11.** `OneSaySpecMetadata.servedContractProtocols` is `<int>[5, 6, 7, 8, 9, 10, 11]` and `currentContractProtocol` is `11` (SDK default stays `5`). `DeviceSummary` adds optional `callSetup` (`call_setup`) and `lastFirmwareUpdate` (`last_firmware_update`), and eight new error codes are added (`acl_list_full`, `capacity_exceeded`, `memory_backend_unavailable`, `memory_config_invalid`, `memory_config_unsupported`, `no_active_turn`, `sandbox_not_configured`, `unsupported_content`).

### Fixed

- **Generation media keys are installed.** For contract protocol 7 and later, `getRTCMediaKeys` returns one `currentKey` per publisher (`keyModel: "generation"`) and no `keys` list. The SDK installed nothing from such a response and still reported success. It now installs each receiver's and then the sender's `currentKey` at ring slot `keyGeneration % 16`, activates the sender's slot, and throws `sdk.rtc_encryption` without installing anything when an entry has no `currentKey` or does not validate. The epoch keys of contract protocols 5 and 6 are still accepted.
- **E2EE frame keys match the other SDKs.** `OneSayE2eeKeyProvider.create` now derives frame keys with HKDF, matching the JavaScript, Swift, Go and C++ SDKs. Earlier builds used LiveKit's default PBKDF2, so in a mixed E2EE call participants on different SDKs could not decrypt each other's media. `BaseKeyProvider.create` has no key-derivation option, so the SDK creates the key provider with `flutter_webrtc`'s `KeyProviderOptions(keyDerivationAlgorithm: KeyDerivationAlgorithm.kHKDF)` and wraps it with upstream's public `BaseKeyProvider` constructor; the salt stays LiveKit's default. A key provider passed to `withKeyProvider` must use HKDF too. A 0.2.1 client and a 0.2.0 client of this SDK cannot decrypt each other: update every Flutter participant of an E2EE call together.
- **Key install errors are typed.** A key install or sender activation that LiveKit refuses now throws a non-retryable `OneSayError` of type `sdk.rtc_encryption` (`resource_state_invalid`) with a fixed message instead of the upstream exception.
- **Sender keys count as installed only after activation.** A refresh after a failed sender activation now installs and activates the sender key again instead of skipping it as already installed.

## 0.2.0 (preview)

### Changed

- **Device mode defaults to the Agent profile `call`.** `OneSayTokenSourceCore.defaultDeviceAgentProfile` is now `call`: the Environment's realtime AI Agent and the one Agent profile OneSay offers. The earlier default, `voice.realtime.v1`, is not an Agent profile, so no Agent joined those calls. The service refuses any other profile with 404 `resource_not_found` (`details.resource` is `agent_profile`) before it creates anything.
- **Generated OpenAPI spec and models updated for Contract Protocols 5–8.** Regenerated `generated_spec.dart` and `generated_models.dart` with served Contract Protocols `[5, 6, 7, 8]`, `getRTCMediaKeys` protocol declaration support, published Agent Profile error codes and grants, and generation-based `RTCMediaKeysResource` (`keyModel`, `currentKey`, nullable `keys` and `expiresAt`) DTO updates.
- **Null-safe E2EE key poller and stamped `0.2.0` packages.** `OneSayE2eeKeyPoller` now safely handles nullable `keys` lists in generation-based `RTCMediaKeysResource` responses, and exported `pubspec.yaml` manifests stamp `version: 0.2.0`.

## 0.1.0 (preview)

The initial preview release of OneSay Flutter SDK (`onesay_core` + `onesay_flutter`). APIs may change during 0.x.

### Added

- **`packages/onesay_core` (pure Dart 3, zero external Pub dependencies):** Deterministic OpenAPI-generated operation specs and immutable DTOs, `OneSayControlClient`, bounded `DartIoOneSayTransport` (`1 MiB` Control / `64 KiB` RTC & Guest, redirect refusal, cooperative cancellation), pure-Dart RFC 6234 SHA-256 / RFC 2104 HMAC-SHA256 / RFC 5869 HKDF-SHA256 (`OneSayCrypto`), `OneSayCanonicalJson`, `OneSayConsentDigest`, `OneSayIdempotency`, structured `OneSayError`, RFC 8628 hardware companion QR pairing (`OneSayHardwarePairing`, `lookupDevicePairing`, `claimDevicePairing`, `listMyDevices`), `OneSayTokenSourceCore`, monotonic `(state, epoch)` `OneSayConsentStateMachine`, opt-in 15 s `OneSayE2eeKeyPoller`, and post-disconnect `fetchCallEndReason`.
- **`packages/onesay_flutter` (Flutter + `livekit_client: ^2.6.0`):** Thin bridge directly implementing upstream `TokenSourceConfigurable` (`OneSayTokenSource`), non-intrusive `EventsListener<RoomEvent>` observer (`OneSayConsentObserver`), and opt-in `BaseKeyProvider` / `E2EEOptions` wiring (`OneSayE2eeKeyProvider`) against unmodified `livekit/client-sdk-flutter`.
- **Flutter starter example (`examples/agent_starter_flutter`):** Reference Material app combining stock `livekit_client` `Room`, `OneSayTokenSource`, `OneSayConsentObserver`, visitor content consent controls, iOS/Android permissions guidance, and RFC 8628 hardware companion QR pairing.

### Known limits

- `packages/onesay_core` and all conformance and loopback `HttpServer` tests are verified under Dart 3 (`dart analyze --fatal-infos --fatal-warnings` and `dart run tool/verify_conformance.dart`). Flutter-target linking of `packages/onesay_flutter` against `livekit_client: ^2.6.0` and physical iOS/Android hardware AEC verification require the Flutter SDK and physical mobile devices.
- Legacy non-LiveKit Task WebSocket binary dictation is intentionally excluded from the Flutter SDK core.
