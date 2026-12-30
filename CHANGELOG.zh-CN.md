# 更新日志

[English](CHANGELOG.md) | [简体中文](CHANGELOG.zh-CN.md)

## 0.2.1（预览版）

### 变更

- **E2EE媒体密钥不再轮询**。`OneSayMediaKeyController`（位于`onesay_core`）取代`OneSayE2eeKeyPoller`。通话加入时获取一次密钥（在`room.connect(...)`之前`await e2ee.refresh()`），此后只在收到服务端轮换通知（主题为`onesay.e2ee.rotate`、没有发送方参与者的LiveKit数据）、房间重连，或轨道E2EE失败、收到尚无密钥的发布者轨道后有界自愈时刷新。`OneSayE2eeKeyProvider.attachRoom(room)`把标准`Room`的事件接入控制器，`OneSayMediaKeyController.isServerRotationNotice`负责确认通知来自服务端。`OneSayE2eeKeyProvider.create`与`withKeyProvider`新增`roomId`参数和可选的`onFailed`回调；`stop()`与`detachRoom()`改为返回`Future`。15秒轮询循环、`start()`、`pollInterval`与`defaultPollInterval`、`OneSayE2eeKeyPollErrorEvent`、按时间激活发送端密钥以及`deriveMediaSubkey`均已移除：密钥按签发原样安装，由LiveKit自行派生帧密钥。`OneSayCrypto.hkdfSha256`仍可使用。
- **`livekit_client`最低版本提高到2.9.0**。`packages/onesay_flutter`与`examples/agent_starter_flutter`现依赖`livekit_client: ^2.9.0`，并声明它要求的工具链下限Dart 3.6与Flutter 3.27。媒体密钥现在会真正装入，旧版本因此不安全或不完整：2.8.0之前的`livekit_client`会以info级别用base64记录每个装入的E2EE密钥，2.7.0之前恢复连接时不发出`RoomReconnectedEvent`，这类重连后的密钥读取不会执行。此前标注的Flutter 3.22同样无法满足，因为`livekit_client`从2.6.0起就要求Flutter 3.27。
- **E2EE只加密媒体**。请传入`RoomOptions(e2eeOptions: e2ee.e2eeOptions)`，不再使用`RoomOptions(encryption: ...)`。`e2eeOptions`只加密媒体，与JavaScript SDK一致；`encryption`还会加密数据包，并非每个OneSay参与者都能解密。上游已将`e2eeOptions`标为弃用，示例因此加上`// ignore: deprecated_member_use`。
- **新增直接依赖`flutter_webrtc`**。`onesay_flutter`依赖`flutter_webrtc: '>=1.5.2 <2.0.0'`，即`livekit_client`自身固定的WebRTC包（`livekit_client` 2.9.0固定为1.5.2），用于在其`KeyProviderOptions`中选择HKDF。
- **`DevicePairingStartRequest.gatewayHost`改为可选（`String?`）**。不再是必填构造参数，并新增可选字段`applicationType`。
- **生成的OpenAPI契约与模型更新至接口约定协议5–11**。`OneSaySpecMetadata.servedContractProtocols`现为`<int>[5, 6, 7, 8, 9, 10, 11]`，`currentContractProtocol`为`11`（SDK默认协议仍为`5`）；`DeviceSummary`新增可选字段`callSetup`（`call_setup`）与`lastFirmwareUpdate`（`last_firmware_update`）；新增8个错误码（`acl_list_full`、`capacity_exceeded`、`memory_backend_unavailable`、`memory_config_invalid`、`memory_config_unsupported`、`no_active_turn`、`sandbox_not_configured`、`unsupported_content`）。

### 修复

- **轮次媒体密钥现在会被安装**。接口协议7及以上的`getRTCMediaKeys`为每位发布者返回一个`currentKey`（`keyModel: "generation"`），不再返回`keys`列表。此前SDK对这类响应一个密钥都没有安装，却仍报告成功。现在会先安装每个接收端的`currentKey`，再安装发送端的，均装入环形槽位`keyGeneration % 16`，并激活发送端槽位；条目缺少`currentKey`或校验不通过时直接抛出`sdk.rtc_encryption`，不安装任何密钥。接口协议5和6的纪元密钥仍然支持。
- **E2EE帧密钥与其他SDK一致**。`OneSayE2eeKeyProvider.create`现在用HKDF派生帧密钥，与JavaScript、Swift、Go和C++ SDK一致。此前版本使用LiveKit默认的PBKDF2，混合使用不同SDK的E2EE通话中，参与者无法解密彼此的媒体。`BaseKeyProvider.create`没有密钥派生选项，因此SDK用`flutter_webrtc`的`KeyProviderOptions(keyDerivationAlgorithm: KeyDerivationAlgorithm.kHKDF)`创建密钥提供方，再用上游公开的`BaseKeyProvider`构造函数封装；盐值保持LiveKit默认值。传给`withKeyProvider`的密钥提供方也必须使用HKDF。本SDK的0.2.1客户端与0.2.0客户端之间无法互相解密：同一E2EE通话中的所有Flutter参与者需要一起升级。
- **密钥安装错误改为类型化错误**。LiveKit拒绝安装密钥或激活发送端时，现在抛出不可重试的`OneSayError`，类型为`sdk.rtc_encryption`（`resource_state_invalid`），消息固定，不再直接抛出上游异常。
- **发送端密钥在激活成功后才记为已安装**。发送端激活失败后的下一次刷新会重新安装并激活发送端密钥，不再当作已安装而跳过。

## 0.2.0（预览版）

### 变更

- **设备模式默认使用Agent预设`call`**。`OneSayTokenSourceCore.defaultDeviceAgentProfile`现为`call`，即所在环境的实时AI Agent，也是OneSay提供的唯一Agent预设。之前的默认值`voice.realtime.v1`不是Agent预设，所以这类通话不会有Agent加入。对于其他预设，服务会在创建任何内容之前拒绝，返回404 `resource_not_found`（`details.resource`为`agent_profile`）。
- **生成的OpenAPI契约与模型更新至接口协议5–8**。重新生成`generated_spec.dart`与`generated_models.dart`，包含已提供服务的接口协议`[5, 6, 7, 8]`、`getRTCMediaKeys`协议声明支持、已发布的Agent预设错误码与授权，以及基于轮次的`RTCMediaKeysResource`（`keyModel`、`currentKey`、可空`keys`与`expiresAt`）DTO更新。
- **E2EE密钥轮询器空安全处理与`0.2.0`包版本标记**。`OneSayE2eeKeyPoller`现可安全处理基于轮次的`RTCMediaKeysResource`响应中的可空`keys`列表，导出的`pubspec.yaml`清单已标记`version: 0.2.0`。

## 0.1.0（预览版）

OneSay Flutter SDK（`onesay_core` + `onesay_flutter`）首个预览版本。0.x期间API可能变化。

### 新增

- **`packages/onesay_core`（纯Dart 3，零外部Pub依赖）：** 确定性OpenAPI生成的操作描述与不可变DTO、`OneSayControlClient`、有界`DartIoOneSayTransport`（中枢`1 MiB` / RTC与访客`64 KiB`、拒绝重定向、协作取消）、纯Dart RFC 6234 SHA-256 / RFC 2104 HMAC-SHA256 / RFC 5869 HKDF-SHA256（`OneSayCrypto`）、`OneSayCanonicalJson`、`OneSayConsentDigest`、`OneSayIdempotency`、结构化`OneSayError`、RFC 8628硬件伴侣二维码配对工具（`OneSayHardwarePairing`、`lookupDevicePairing`、`claimDevicePairing`、`listMyDevices`）、`OneSayTokenSourceCore`、单调`(state, epoch)`状态机`OneSayConsentStateMachine`、可选15秒`OneSayE2eeKeyPoller`以及断线后诊断辅助`fetchCallEndReason`。
- **`packages/onesay_flutter`（Flutter + `livekit_client: ^2.6.0`）：** 直接对接未修改上游`livekit/client-sdk-flutter`的薄桥接层，提供`OneSayTokenSource`（`TokenSourceConfigurable`）、非侵入式`EventsListener<RoomEvent>`监听器（`OneSayConsentObserver`）以及可选`BaseKeyProvider` / `E2EEOptions`接线（`OneSayE2eeKeyProvider`）。
- **Flutter示例应用（`examples/agent_starter_flutter`）：** 结合标准`livekit_client` `Room`、`OneSayTokenSource`、`OneSayConsentObserver`、访客内容同意控制、iOS/Android权限说明与RFC 8628硬件伴侣扫码配对的完整示例。

### 已知限制

- `packages/onesay_core`及全部契约向量与本地回环`HttpServer`测试已在Dart 3下通过`dart analyze --fatal-infos --fatal-warnings`与`dart run tool/verify_conformance.dart`。`packages/onesay_flutter`对接`livekit_client: ^2.6.0`的应用编译链接以及iOS/Android真机硬件回声消除验证需要Flutter SDK与真机环境完成。
- Flutter SDK核心包不包含旧版非LiveKit的Task WebSocket二进制听写通道。
