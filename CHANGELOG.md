# Changelog

[English](CHANGELOG.md) | [简体中文](CHANGELOG.zh-CN.md)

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
