# Security

## Reporting a vulnerability

Report it privately to `security@onesay.com`. Please do not open a public issue.

Include the SDK version, the Dart / Flutter version and target OS, the steps to reproduce, and the impact. Do not send credentials, join secrets, or access tokens. OneSay acknowledges receipt within 3 working days.

## Supported versions

During the preview, security fixes go to the latest published version only.

| Version | Security fixes |
| --- | --- |
| Latest published version | Yes |
| Earlier versions | No |

## What this SDK assumes

- **The client is public.** Anything in a Flutter mobile, desktop, or web bundle can be inspected and modified. Every authorization is checked on OneSay's servers, also for a client that bypasses this SDK.
- **No long-lived secret belongs in client code.** Issue short-lived user tokens from your own backend and never embed `osp_*` API keys in client apps.
- **Zeroize call secrets on hangup.** Call `tokenSource.clearSecrets()` when a call ends and allocate a fresh `OneSayTokenSource` for the next call.
- **Treat logs with care.** Do not log tokens, join secrets, rejoin secrets, connection material, or user content.

## Dependencies

`packages/onesay_core` has zero external Pub dependencies. `packages/onesay_flutter` depends on `livekit_client` (`^2.6.0`), listed in `THIRD_PARTY_NOTICES.md`. Your app's `pubspec.lock` records the exact versions resolved for your build. If you find a problem that you believe lies in a dependency, report it to OneSay as above; you may also report it to its maintainers.

## Your responsibilities

Your backend's credential issuing, your app's secure storage (Keychain / Keystore), your platform permissions, and your users' data are yours.
