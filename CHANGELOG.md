## 1.0.1

- `min_sdk` in the manifest and `--min-sdk` in the `manifest` command: devices below it are not offered the update. Without it, an APK the device cannot install is downloaded once at most and never locks the user out.
- A forced update stays forced when the app is reopened offline.
- `checkInterval` now holds across restarts.
- A malformed `min_version` is reported instead of ignored, and the `manifest` command validates versions.
- A download interrupted during verification is no longer fetched again.
- The dialog closes when the release is withdrawn.

## 1.0.0

First release.

- Direct APK updates: resumable download, SHA-256, package, signature and version checks, system installer.
- Google Play In-App Updates, flexible and immediate.
- App Store lookup by bundle id with an in-app store page.
- `AppUpdateGate`, `AppUpdateTile` and a dialog in English and Indonesian.
- JSON, GitHub Releases and custom sources, forced updates through `min_version`.
- `manifest` command that writes the update manifest.
