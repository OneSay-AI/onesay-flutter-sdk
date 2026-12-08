# 安全

## 报告漏洞

请私下发送到`security@onesay.com`，不要提交公开的issue。

请写明SDK版本、Dart / Flutter版本与目标系统、复现步骤和影响。不要发送凭据、join secret或访问令牌。OneSay会在3个工作日内确认收到。

## 支持的版本

预览期间，安全修复只提供给最新发布的版本。

| 版本 | 安全修复 |
| --- | --- |
| 最新发布的版本 | 提供 |
| 更早的版本 | 不提供 |

## 本SDK的安全前提

- **客户端是公开的。** Flutter移动、桌面或Web应用包中的任何内容都可能被检查和修改。所有授权都在OneSay服务器端检查，对绕过本SDK的客户端也一样。
- **客户端代码中不放长期密钥。** 请由你自己的后端签发短期用户凭据，切勿在客户端应用中嵌入`osp_*` API密钥。
- **挂断时清空通话凭据。** 通话结束时请调用`tokenSource.clearSecrets()`，并为下一次通话创建新的`OneSayTokenSource`。
- **谨慎对待日志。** 不要记录令牌、join secret、rejoin secret、连接材料或用户内容。

## 依赖

`packages/onesay_core`零外部Pub依赖。`packages/onesay_flutter`依赖`livekit_client`（`^2.6.0`），列于`THIRD_PARTY_NOTICES.md`。应用自身的`pubspec.lock`记录构建时实际解析的版本。如果你认为问题出在某个依赖中，请按上述方式告诉OneSay，也可以向其维护者报告。

## 你的责任

后端的凭据签发、应用的安全存储（Keychain / Keystore）、平台权限声明以及用户数据由你负责。
