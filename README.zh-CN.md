<picture><source media="(prefers-color-scheme: dark) and (max-width: 600px)" srcset="assets/banner-dark-640.png"><source media="(prefers-color-scheme: light) and (max-width: 600px)" srcset="assets/banner-light-640.png"><source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark-1280.png"><img alt="OneSay Flutter SDK：面向Flutter与Dart应用的实时语音" src="assets/banner-light-1280.png" width="100%"></picture>

# OneSay Flutter SDK

为Flutter与Dart应用接入OneSay实时语音与硬件伴侣能力：基于OpenAPI生成的确定性中枢API契约、直接组合未修改上游LiveKit `livekit_client` `Room`与`Session`的加入前`TokenSource`、访客内容同意及RFC 8628硬件配对，使用Dart 3编写。

**预览版** · Dart 3.4+ / Flutter 3.27+ · iOS、Android、macOS、Windows、Linux、Web · [English](README.md) | [简体中文](README.zh-CN.md)

> 预览期间API可能变化。

## 功能

| 能力 | 说明 |
| --- | --- |
| LiveKit `TokenSource`桥接 | `OneSayTokenSource`直接实现上游`TokenSourceConfigurable`，可直接对接标准`livekit_client` `Room`与`Session`，不封装也不隐藏原生媒体API |
| 加入前准入模式 | 支持访客通话链接（`POST /v1/agent-calls/join`，内置内存态`rejoin_secret`轮换）、已认证房间准入（`POST /v1/rtc/connections`，内置HTTP 202准备态重试）及设备发起通话（`POST /v1/devices/{deviceId}/agent-calls`） |
| 原生音频控制权 | 未修改上游`livekit_client`（经由`flutter_webrtc`）独占管理iOS `AVAudioSession`与Android `AudioManager`语音路由及硬件回声消除 |
| 访客内容同意 | 提供单调`(state, epoch)`状态机`OneSayConsentStateMachine`（`Stream`）、非侵入式`EventsListener<RoomEvent>`监听器（`OneSayConsentObserver`）以及直接席位授予/撤回接口 |
| 可选E2EE媒体密钥 | `OneSayMediaKeyController`与`OneSayE2eeKeyProvider`把OneSay媒体密钥装入上游`BaseKeyProvider`（经HKDF派生帧密钥，与JavaScript SDK一致）与只加密媒体的`E2EEOptions`：加入时获取一次，此后在收到经LiveKit数据下发的服务端轮换通知、重连，或E2EE失败、收到尚无密钥的轨道后有界自愈时刷新，不做轮询 |
| 硬件伴侣配对 | 提供带重复参数拒绝与Crockford Base32规范化的RFC 8628二维码URL解析（`OneSayHardwarePairing`），支持`lookupDevicePairing`、`claimDevicePairing`与`listMyDevices` |
| 零外部依赖纯Dart核心 | `packages/onesay_core`仅使用Dart标准库（纯Dart RFC 6234 SHA-256、RFC 2104 HMAC-SHA256、RFC 5869 HKDF-SHA256、有界`DartIoOneSayTransport`），可完全离线通过`dart analyze --fatal-infos --fatal-warnings`与契约测试 |

## 架构

| 包模块 | 运行环境 | 职责 |
| --- | --- | --- |
| `packages/onesay_core` | 纯Dart 3（零外部依赖） | 生成的OpenAPI 3.1操作描述与不可变DTO、`OneSayControlClient`、有界`DartIoOneSayTransport`（中枢`1 MiB` / RTC与访客`64 KiB`）、`OneSayCrypto`（SHA-256 / HMAC-SHA256 / HKDF-SHA256）、`OneSayCanonicalJson`、`OneSayConsentDigest`、`OneSayIdempotency`、`OneSayError`、`OneSayHardwarePairing`、`OneSayTokenSourceCore`、`OneSayConsentStateMachine`、`OneSayMediaKeyController`以及`fetchCallEndReason` |
| `packages/onesay_flutter` | Flutter（`livekit_client: ^2.9.0`） | 面向未修改上游[`livekit/client-sdk-flutter`](https://github.com/livekit/client-sdk-flutter)的薄桥接层，提供`OneSayTokenSource`、`OneSayConsentObserver`与`OneSayE2eeKeyProvider` |
| `examples/agent_starter_flutter` | Flutter Material应用 | 完整示例应用，结合标准`livekit_client` `Room`、`OneSayTokenSource`、`OneSayConsentObserver`、访客内容同意控制与RFC 8628硬件配对 |

## 环境要求

- **Dart 3.4或更高版本：** `packages/onesay_core`零外部Pub依赖，可在任何Dart SDK环境中直接分析与测试。
- **Flutter 3.27或更高版本（Dart 3.6或更高版本）：** 适用于`packages/onesay_flutter`与`examples/agent_starter_flutter`。
- **上游LiveKit Flutter SDK：** `packages/onesay_flutter`依赖未修改上游[`livekit/client-sdk-flutter`](https://github.com/livekit/client-sdk-flutter)（`livekit_client: ^2.9.0`）。
- **OneSay账号和项目。** 默认连接`OneSayEnvironment.production`（`https://api.onesay.com`）。如需连接其他地域节点，请传入`OneSayEnvironment.custom(baseUrl)`；实时媒体地址由加入前准入响应动态下发。

## 安装

在Flutter应用的`pubspec.yaml`中通过Git依赖引入并固定到标签`v0.2.1`：

```yaml
dependencies:
  livekit_client: ^2.9.0
  onesay_flutter:
    git:
      url: https://github.com/OneSay-AI/onesay-flutter-sdk.git
      ref: v0.2.1
      path: packages/onesay_flutter
```

仅需纯Dart中枢API客户端与加入前TokenSource核心的CLI或服务端工具项目可直接引入`onesay_core`：

```yaml
dependencies:
  onesay_core:
    git:
      url: https://github.com/OneSay-AI/onesay-flutter-sdk.git
      ref: v0.2.1
      path: packages/onesay_core
```

## 快速入门

### 使用标准LiveKit `Room`加入访客AI Agent通话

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

// 挂断时清空内存中的席位凭据，并为下一次通话创建新的TokenSource：
await observer.detach();
await room.disconnect();
await room.dispose();
tokenSource.clearSecrets();
await consentSm.dispose();
```

### 硬件伴侣二维码配对（RFC 8628）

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

关键说明：

- **默认环境：** 省略`environment`（或传入`OneSayEnvironment.production`）默认连接`https://api.onesay.com`。连接其他地域节点时传入`OneSayEnvironment.custom(baseUrl)`。
- **仅使用短期Token：** 客户端应用切勿内嵌`osp_*`服务端API密钥。`OneSayControlClient`在构造时及每次`tokenProvider`返回时均会拒绝`osp_*`凭据。
- **服务端权威校验JWT过期：** SDK不在本地拿设备时钟比对JWT `exp`，避免设备时钟偏差导致误拒。
- **音频控制权：** 常规语音应用切勿引入`audio_session`或直接修改iOS `AVAudioSession` / Android `AudioManager`；标准`livekit_client`自动管理原生音频路由与硬件回声消除。

包含iOS/Android权限配置、访客内容同意与可选E2EE密钥投递的完整步骤请阅读[快速入门](docs/QUICKSTART.zh-CN.md)。

## 验证范围说明

- `packages/onesay_core`（中枢客户端、纯Dart SHA-256 / HMAC-SHA256 / HKDF-SHA256、规范JSON与同意摘要、RFC 8628硬件配对、`OneSayTokenSourceCore`、`OneSayConsentStateMachine`、`OneSayMediaKeyController`、本地回环`HttpServer`传输测试及契约向量）已在Dart 3下通过`dart analyze --fatal-infos --fatal-warnings`（`No issues found!`）与`dart run packages/onesay_core/tool/verify_conformance.dart`。
- `packages/onesay_flutter`对接`livekit_client: ^2.9.0`与`examples/agent_starter_flutter`的应用级编译链接需要Flutter SDK（`flutter pub get` / `flutter test`），端到端麦克风权限与硬件回声消除需在iOS/Android真机上验证。

## 示例

| 示例 | 说明 |
| --- | --- |
| [`examples/agent_starter_flutter`](examples/agent_starter_flutter/README.md) | 完整的Flutter Material示例应用，结合标准`livekit_client` `Room`、`OneSayTokenSource`、`OneSayConsentObserver`、访客内容同意控制、平台权限说明与RFC 8628硬件伴侣扫码配对 |

## 文档

- [快速入门：在Flutter中接入AI Agent通话与硬件配对](docs/QUICKSTART.zh-CN.md)
- [Flutter示例说明（英文）](examples/agent_starter_flutter/README.md)
- [OneSay开发者文档与API参考](https://developers.onesay.com/zh-CN/)
- [更新日志](CHANGELOG.zh-CN.md)

## 安全

请假定SDK、应用包、协议及设备端处理的连接材料均可被不受信任的客户端观察和复现。客户端内的检查不授予任何权限，所有鉴权、用户同意、委托与额度检查均由OneSay服务端统一执行。

切勿在应用中嵌入平台或服务商密钥，也不要在日志中输出真实凭据。

报告安全漏洞请见[SECURITY.zh-CN.md](SECURITY.zh-CN.md)。

## 参与贡献

请见[CONTRIBUTING.zh-CN.md](CONTRIBUTING.zh-CN.md)。

## 联系方式

- SDK咨询：`sdk@onesay.com`
- 安全报告：`security@onesay.com`（见[SECURITY.zh-CN.md](SECURITY.zh-CN.md)）

## 许可证

OneSay自身源代码采用Apache License 2.0，详见[LICENSE](LICENSE)与[NOTICE](NOTICE)。

第三方软件包保留各自许可证（包括来自`livekit/client-sdk-flutter`的`livekit_client`），列于[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
