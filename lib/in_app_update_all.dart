/// In-app updates for direct APK distribution, Google Play and the App Store.
library;

export 'src/app_version.dart';
export 'src/models.dart' hide PlayInfo;
export 'src/release.dart';
export 'src/source.dart'
    hide lookupAppStore, parseAppStoreLookup, parseGitHubRelease;
export 'src/strings.dart';
export 'src/ui/app_update_dialog.dart';
export 'src/ui/app_update_gate.dart';
export 'src/ui/app_update_tile.dart';
export 'src/updater.dart';
