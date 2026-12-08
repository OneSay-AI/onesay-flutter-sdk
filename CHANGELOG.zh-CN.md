# 更新日志

[English](CHANGELOG.md) | [简体中文](CHANGELOG.zh-CN.md)

## 0.1.0（预览版）

OneSay Flutter SDK（`onesay_core` + `onesay_flutter`）首个预览版本。0.x期间API可能变化。

### 新增

- **`packages/onesay_core`（纯Dart 3，零外部Pub依赖）：** 确定性OpenAPI生成的操作描述与不可变DTO、`OneSayControlClient`、有界`DartIoOneSayTransport`（中枢`1 MiB` / RTC与访客`64 KiB`、拒绝重定向、协作取消）、纯Dart RFC 6234 SHA-256 / RFC 2104 HMAC-SHA256 / RFC 5869 HKDF-SHA256（`OneSayCrypto`）、`OneSayCanonicalJson`、`OneSayConsentDigest`、`OneSayIdempotency`、结构化`OneSayError`、RFC 8628硬件伴侣二维码配对工具（`OneSayHardwarePairing`、`lookupDevicePairing`、`claimDevicePairing`、`listMyDevices`）、`OneSayTokenSourceCore`、单调`(state, epoch)`状态机`OneSayConsentStateMachine`、可选15秒`OneSayE2eeKeyPoller`以及断线后诊断辅助`fetchCallEndReason`。
- **`packages/onesay_flutter`（Flutter + `livekit_client: ^2.6.0`）：** 直接对接未修改上游`livekit/client-sdk-flutter`的薄桥接层，提供`OneSayTokenSource`（`TokenSourceConfigurable`）、非侵入式`EventsListener<RoomEvent>`监听器（`OneSayConsentObserver`）以及可选`BaseKeyProvider` / `E2EEOptions`接线（`OneSayE2eeKeyProvider`）。
- **Flutter示例应用（`examples/agent_starter_flutter`）：** 结合标准`livekit_client` `Room`、`OneSayTokenSource`、`OneSayConsentObserver`、访客内容同意控制、iOS/Android权限说明与RFC 8628硬件伴侣扫码配对的完整示例。

### 已知限制

- `packages/onesay_core`及全部契约向量与本地回环`HttpServer`测试已在Dart 3下通过`dart analyze --fatal-infos --fatal-warnings`与`dart run tool/verify_conformance.dart`。`packages/onesay_flutter`对接`livekit_client: ^2.6.0`的应用编译链接以及iOS/Android真机硬件回声消除验证需要Flutter SDK与真机环境完成。
- Flutter SDK核心包不包含旧版非LiveKit的Task WebSocket二进制听写通道。
