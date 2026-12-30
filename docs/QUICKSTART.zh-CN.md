# 快速入门：在Flutter中接入AI Agent通话与硬件配对

[English](QUICKSTART.md) | [简体中文](QUICKSTART.zh-CN.md)

在Flutter应用中通过未修改的`livekit_client` `Room`接入OneSay AI Agent语音通话，观察并更新访客内容同意，以及使用RFC 8628二维码配对OneSay OS硬件设备。

## 准备工作

- `onesay_core`需要Dart 3.4+，`onesay_flutter`需要Flutter 3.27+（Dart 3.6+）。
- 配置平台麦克风权限（iOS `Info.plist`中的`NSMicrophoneUsageDescription`；Android `AndroidManifest.xml`中的`RECORD_AUDIO`、`INTERNET`、`MODIFY_AUDIO_SETTINGS`、`BLUETOOTH_CONNECT`与Android 14+ `FOREGROUND_SERVICE_MICROPHONE`）。
- OneSay账号和项目。默认连接`OneSayEnvironment.production`（`https://api.onesay.com`）；连接其他地域节点时传入`OneSayEnvironment.custom(baseUrl)`。
- 访客AI Agent通话：由自有后端或通话链接签发的43位`join_secret`。
- 已认证房间通话与硬件配对：由Token提供器返回的短期用户Bearer Token（切勿使用`osp_*`服务端API密钥）。

## 1. 引入Flutter依赖

在`pubspec.yaml`中添加`onesay_flutter`与`livekit_client`：

```yaml
dependencies:
  livekit_client: ^2.9.0
  onesay_flutter:
    git:
      url: https://github.com/OneSay-AI/onesay-flutter-sdk.git
      ref: v0.2.1
      path: packages/onesay_flutter
```

## 2. 加入访客AI Agent通话

通过`OneSayTokenSource`获取加入前凭据并直接连接标准`livekit_client` `Room`：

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

`OneSayTokenSource`同时实现了上游`TokenSourceConfigurable`（`fetch(TokenRequestOptions)`），可直接传入LiveKit `Session`或调用`toCustomTokenSource()`。`Room`上的全部上游音频、视频、数据、文本/字节流与RPC接口均可直接使用。

## 3. 观察与更新访客内容同意

将`OneSayConsentObserver`作为非侵入式`EventsListener<RoomEvent>`附加到`room`：

```dart
final OneSayConsentObserver observer = OneSayConsentObserver.fromTokenSource(
  stateMachine: consentSm,
  tokenSource: tokenSource,
);
await observer.attach(room);

// 由访客自己按下，按一次只发一次请求；失败时告诉访客，代码不重发。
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

**只有访客自己按下，才能给出或撤回用户同意。** 授予和撤回方法只能在访客按下按钮的处理函数里调用，不能在加入、重连、定时器或后台调用。按一次只发一次请求。请求失败或没有收到答复时，告诉访客尚未确认，由访客再按一次；即使错误标记为可重试，也不要用代码自动重发。收到确认之前，状态应显示为“未确认”，不要显示为“未同意”，因为请求可能已经生效。只有撤回请求成功后，才能显示已撤回。

## 4. 干净结束通话

挂断时立即清空内存中的席位凭据，并为下一次通话创建新的`OneSayTokenSource`与`Room`：

```dart
await observer.detach();
await room.disconnect();
await room.dispose();
tokenSource.clearSecrets();
await consentSm.dispose();
```

## 5. 已认证房间准入

用于已登录用户加入授权房间（`POST /v1/rtc/connections`）：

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

`OneSayTokenSourceCore`会自动按有界`:ready-<n>`幂等键重试HTTP `202`房间准备响应。

## 6. 可选E2EE媒体密钥

对于以媒体加密方式准入的连接，从准入结果（`tokenSource.core.lastAdmission`）中取得`connectionId`、`roomId`与`connectionGeneration`：

```dart
final OneSayE2eeKeyProvider e2ee = await OneSayE2eeKeyProvider.create(
  control: control,
  connectionId: connectionId,
  roomId: roomId,
  connectionGeneration: connectionGeneration,
  onFailed: (OneSayError error) {
    // 后台刷新密钥失败；已安装的密钥保留，通话继续。
  },
);

final Room room = Room(
  // ignore: deprecated_member_use
  roomOptions: RoomOptions(e2eeOptions: e2ee.e2eeOptions), // 只加密媒体，与JavaScript SDK一致
);
e2ee.attachRoom(room);
await e2ee.refresh(); // 加入时的密钥：无法安装时抛出异常，加入随之失败。
await room.connect(credentials.serverUrl, credentials.participantToken);

// 房间断开后：
// await e2ee.stop();
```

`RoomOptions.e2eeOptions`只加密媒体，与JavaScript SDK一致；上游较新的`RoomOptions.encryption`还会加密数据包，并非每个OneSay参与者都能解密。帧密钥经HKDF派生，因此与JavaScript SDK及其他OneSay SDK一致。

密钥在加入时获取一次。`attachRoom`监听标准`Room`的事件，只有在服务端发来轮换通知（主题为`onesay.e2ee.rotate`、没有发送方参与者的LiveKit数据）、房间重连，或轨道E2EE失败、收到尚无密钥的发布者轨道（按有界退避）时才再次获取密钥，不做轮询。接收端密钥先于本地发送端密钥安装，随后激活发送端的密钥索引，之后发布的本地轨道同样使用该索引。

## 7. 硬件伴侣二维码配对（RFC 8628）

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

## 8. 音频控制权

常规语音应用切勿安装`audio_session`或直接配置原生iOS `AVAudioSession` / Android `AudioManager`语音路由；未修改的`livekit_client`自动独占管理音频路由与硬件回声消除。

## 常见问题

| 错误 / 现象 | 含义与处理 |
| --- | --- |
| `token_invalid`或`authentication_required` | 传入了`osp_*`服务端密钥或缺少Bearer Token——请由`tokenProvider`返回短期用户Token |
| `grant_missing`（403）或`room_closed`（409） | 准入被拒绝或房间已关闭——请先重新获取授权，不要直接重试 |
| `pairing_code_invalid`（400）或`pairing_session_expired`（410） | 6位配对码格式无效或已过期——请在设备上重新发起配对 |
| `device_already_claimed`（409） | 设备已绑定其他所有者——需先解除绑定或撤销原设备 |
| 调用`clearSecrets()`后再次使用同一个`OneSayTokenSource`失败 | 符合预期——每次新通话请创建新的`OneSayTokenSource`与`Room` |

## 下一步

- [Flutter示例应用说明（英文）](../examples/agent_starter_flutter/README.md)
- [OneSay开发者文档与API参考](https://developers.onesay.com/zh-CN/)
- [OneSay Swift SDK](https://github.com/OneSay-AI/onesay-swift-sdk)
- [OneSay Android SDK](https://github.com/OneSay-AI/onesay-android-sdk)
