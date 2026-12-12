# 更新日志

[English](CHANGELOG.md) | [简体中文](CHANGELOG.zh-CN.md)

## 0.2.0（预览版）

### 变更

- **设备模式默认使用Agent预设`call`**。`OneSayTokenSourceCore.defaultDeviceAgentProfile`现为`call`，即所在环境的实时AI Agent，也是OneSay提供的唯一Agent预设。之前的默认值`voice.realtime.v1`不是Agent预设，所以这类通话不会有Agent加入。对于其他预设，服务会在创建任何内容之前拒绝，返回404 `resource_not_found`（`details.resource`为`agent_profile`）。
- **生成的OpenAPI契约与模型更新至接口协议5–8**。重新生成`generated_spec.dart`与`generated_models.dart`，包含已提供服务的接口协议`[5, 6, 7, 8]`、`getRTCMediaKeys`协议声明支持、已发布的Agent预设错误码与授权，以及基于代次的`RTCMediaKeysResource`（`keyModel`、`currentKey`、可空`keys`与`expiresAt`）DTO更新。
- **E2EE密钥轮询器空安全处理与`0.2.0`包版本标记**。`OneSayE2eeKeyPoller`现可安全处理基于代次的`RTCMediaKeysResource`响应中的可空`keys`列表，导出的`pubspec.yaml`清单已标记`version: 0.2.0`。

## 0.1.0（预览版）

OneSay Flutter SDK（`onesay_core` + `onesay_flutter`）首个预览版本。0.x期间API可能变化。

### 新增

- **`packages/onesay_core`（纯Dart 3，零外部Pub依赖）：** 确定性OpenAPI生成的操作描述与不可变DTO、`OneSayControlClient`、有界`DartIoOneSayTransport`（中枢`1 MiB` / RTC与访客`64 KiB`、拒绝重定向、协作取消）、纯Dart RFC 6234 SHA-256 / RFC 2104 HMAC-SHA256 / RFC 5869 HKDF-SHA256（`OneSayCrypto`）、`OneSayCanonicalJson`、`OneSayConsentDigest`、`OneSayIdempotency`、结构化`OneSayError`、RFC 8628硬件伴侣二维码配对工具（`OneSayHardwarePairing`、`lookupDevicePairing`、`claimDevicePairing`、`listMyDevices`）、`OneSayTokenSourceCore`、单调`(state, epoch)`状态机`OneSayConsentStateMachine`、可选15秒`OneSayE2eeKeyPoller`以及断线后诊断辅助`fetchCallEndReason`。
- **`packages/onesay_flutter`（Flutter + `livekit_client: ^2.6.0`）：** 直接对接未修改上游`livekit/client-sdk-flutter`的薄桥接层，提供`OneSayTokenSource`（`TokenSourceConfigurable`）、非侵入式`EventsListener<RoomEvent>`监听器（`OneSayConsentObserver`）以及可选`BaseKeyProvider` / `E2EEOptions`接线（`OneSayE2eeKeyProvider`）。
- **Flutter示例应用（`examples/agent_starter_flutter`）：** 结合标准`livekit_client` `Room`、`OneSayTokenSource`、`OneSayConsentObserver`、访客内容同意控制、iOS/Android权限说明与RFC 8628硬件伴侣扫码配对的完整示例。

### 已知限制

- `packages/onesay_core`及全部契约向量与本地回环`HttpServer`测试已在Dart 3下通过`dart analyze --fatal-infos --fatal-warnings`与`dart run tool/verify_conformance.dart`。`packages/onesay_flutter`对接`livekit_client: ^2.6.0`的应用编译链接以及iOS/Android真机硬件回声消除验证需要Flutter SDK与真机环境完成。
- Flutter SDK核心包不包含旧版非LiveKit的Task WebSocket二进制听写通道。
