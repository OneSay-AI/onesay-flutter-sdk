# Third-party notices

This SDK's own source is licensed under Apache-2.0; see `LICENSE`. Its source includes no vendored third-party source code. `packages/onesay_core` uses Dart core standard libraries only with zero external Pub dependencies. On Flutter targets, Pub resolves the upstream packages below under their own licenses. Applications that link or distribute them must keep their notices.

| Package | Version | License | Source |
| --- | --- | --- | --- |
| `livekit_client` (`packages/onesay_flutter` dependency) | ^2.6.0 | Apache-2.0 | https://github.com/livekit/client-sdk-flutter |

`livekit_client` brings in its own transitive dependencies (including `flutter_webrtc` and native WebRTC binaries) resolved by Pub according to its upstream `pubspec.yaml`. Read each upstream repository's `LICENSE` and `NOTICE` files for full transitive license terms.
