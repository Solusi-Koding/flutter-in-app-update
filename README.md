# in_app_update_all

In-app updates for every way you ship a Flutter app, behind one API:

| Channel | Platform | What happens |
| --- | --- | --- |
| Direct | Android | Downloads the APK with resume, verifies it, opens the system installer |
| Google Play | Android | Play In-App Updates, flexible or immediate |
| App Store | iOS | Looks up the live version, opens the store page inside the app |

The channel is detected for you. There is no manifest, FileProvider or Kotlin code to add.

## Quick start

```sh
flutter pub add in_app_update_all
```

**1. Wrap the app.**

```dart
import 'package:in_app_update_all/in_app_update_all.dart';

final updater = AppUpdater(
  source: UpdateSource.json('https://example.com/app/update.json'),
);

MaterialApp(
  builder: (context, child) => AppUpdateGate(updater: updater, child: child!),
  home: const HomePage(),
);
```

This works the same with `MaterialApp.router`.

**2. Only if you hand out APKs yourself,** add one line to `android/gradle.properties`:

```properties
inAppUpdate.channel=auto
```

Now `flutter build apk` updates directly and `flutter build appbundle` uses Google Play.

**3. Optionally, add a row to your settings page.**

```dart
AppUpdateTile(updater: updater)
```

If you only publish to stores, skip step 2 and leave `source` out.

## Publishing a direct update

After `flutter build apk --release`, create the manifest and upload both files to the same folder:

```sh
dart run in_app_update_all:manifest \
  --out build/app/outputs/flutter-apk/update.json \
  --notes "Faster checkout" \
  build/app/outputs/flutter-apk/app-release.apk
```

It reads the version from `pubspec.yaml` and fills in size and SHA-256. For `--split-per-abi`, pass all the APKs and each device gets its own. Use `--base-url` when the APKs live somewhere else.

### Manifest format

```json
{
  "version": "1.4.0+27",
  "url": "app-release.apk",
  "sha256": "…",
  "size": 18234567,
  "min_version": "1.2.0",
  "min_sdk": 24,
  "mandatory": false,
  "notes": { "en": "Faster checkout", "id": "Kasir lebih cepat" }
}
```

Only `version` and `url` are required. Set `min_sdk` (`--min-sdk`) to the app's minSdk, so devices with an older Android are not offered an APK they cannot install. `url` may be relative to the manifest. `notes` takes a string, a list, or a map of languages. Per-ABI builds use `apks` instead of `url`:

```json
{
  "version": "1.4.0+27",
  "apks": {
    "arm64-v8a": { "url": "app-arm64-v8a-release.apk", "sha256": "…", "size": 1 },
    "universal": { "url": "app-release.apk", "sha256": "…", "size": 2 }
  }
}
```

### Other sources

```dart
// Latest release of a public GitHub repository. The tag is the version.
UpdateSource.github('owner/repo');

// An endpoint you already have.
UpdateSource.json(
  'https://example.com/api/profile',
  parse: (json) => AppRelease(
    version: AppVersion.tryParse(json['apk_version'])!,
    url: Uri.parse(json['apk_url']),
    sha256: json['apk_sha256'],
  ),
);

// Anything else.
UpdateSource.custom((request) async => fetchRelease(request.app.abis));
```

## Forcing an update

Set `min_version` in the manifest. Installed versions below it get a dialog that cannot be dismissed. This works on all three channels, so a store-only app can host a manifest with just `version` and `min_version`.

`mandatory: true` forces everyone and applies to direct updates only. On Google Play, an `inAppUpdatePriority` of 4 or 5 also forces the update.

## Choosing the channel

`inAppUpdate.channel` in `android/gradle.properties` accepts:

- `play` (default): no install permission in the app
- `direct`: adds `REQUEST_INSTALL_PACKAGES`
- `auto`: `direct` for APKs, `play` for app bundles

`--dart-define=UPDATE_CHANNEL=direct` overrides it for one build. Google Play restricts `REQUEST_INSTALL_PACKAGES`, so never upload a `direct` build there. An APK that was installed by Google Play always updates through Play.

## Custom UI

`AppUpdater` is a `ValueListenable<UpdateState>` and works with any state management:

```dart
await updater.check();   // never throws, see state.error
await updater.update();  // the next step: download, resume, permission, install, open store
updater.pause();
await updater.cancel();
await checkForAppUpdate(context, updater); // check, then dialog or snack bar
```

Keep the gate and replace only the dialog with `dialogBuilder`. Change texts by extending `AppUpdateStrings`. Set `enabled: false` on the gate to hold prompts back during something important.

| `AppUpdater` option | Default | |
| --- | --- | --- |
| `checkInterval` | 6 hours | Time between automatic checks, also across restarts. Google Play and mandatory updates are checked on every launch |
| `remindAfter` | 1 day | How long "Later" lasts |
| `appStoreCountry` | device region, then `us` | Storefront to look up |
| `appStoreSheet` | `true` | Store page inside the app instead of the App Store app |
| `playImmediatePriority` | 4 | Priority that makes a Play update mandatory |

## Good to know

- **Apps on `material_ui`** work as they are, but the built-in UI falls back to the default Material theme. Put `MaterialUiCompatibilityBridge` around the gate to pass your theme on.
- **Android developer verification.** Since September 30, 2026, Google requires apps on certified devices in Brazil, Indonesia, Singapore and Thailand to be registered by a verified developer, with more countries to follow. Register your package name and signing key before handing out APKs, see [the guide](https://developer.android.com/developer-verification/guides).
- **Same signing key.** Android only installs an update signed with the same key as the installed app. A debug build cannot update to a release build.
- **Do not go from split to universal APKs** without raising the build number above the split codes. `--split-per-abi` turns build 27 into 2027 on arm64, and Android treats a universal 27 as a downgrade.
- **Build-only updates of split APKs** (`1.0.0+1` to `1.0.0+2`) are detected while the build number is below 1000. Above that, raise the version name.
- **Downloads run while the app is alive.** If the system kills it, the next launch offers to resume.
- **Only https** is accepted. `allowHttp: true` is there for local testing.
- **Google Play** only serves updates to apps installed from Play. Use internal app sharing or a test track.
- **The store sheet** does not work in the iOS simulator. Use a device.

## Requirements

Flutter 3.32, Android 7.0 (API 24) as set by current Flutter, iOS 13. Developed and tested with Flutter 3.47.

## License

MIT
