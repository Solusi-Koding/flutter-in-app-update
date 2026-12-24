import 'package:flutter/foundation.dart';

import 'app_version.dart';
import 'release.dart';

/// Where updates come from.
enum UpdateChannel {
  /// App Store on iOS. On Android, direct when the build was made for it and
  /// the app was not installed by Google Play, otherwise Play.
  auto,
  direct,
  play,
  appStore,
}

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,

  /// A partial download is on disk and can be resumed.
  paused,

  /// Downloaded and waiting for the install step.
  ready,

  /// Android needs the "install unknown apps" permission first.
  permissionRequired,

  /// The system installer is open, or Play is applying the update.
  installing,
  failed,
}

enum UpdateErrorCode {
  network,
  timeout,
  server,
  storageFull,
  invalidFile,
  checksumMismatch,
  packageMismatch,
  signatureMismatch,

  /// The APK has a lower versionCode than the installed app.
  downgrade,

  /// The APK needs a newer Android version.
  incompatible,
  fileMissing,
  installerUnavailable,

  /// Google Play could not serve the update, for example because the app was
  /// not installed from Play.
  play,

  /// Missing source, or the Android build lacks direct install support.
  notConfigured,
  unknown,
}

class UpdateException implements Exception {
  const UpdateException(this.code, [this.detail]);

  final UpdateErrorCode code;

  /// Technical detail for logs, not for users.
  final String? detail;

  @override
  String toString() =>
      'UpdateException(${code.name}${detail == null ? '' : ': $detail'})';
}

/// Facts about the installed app and device.
@immutable
class AppInfo {
  const AppInfo({
    required this.packageName,
    required this.version,
    this.installer,
    this.directSupported = false,
    this.abis = const [],
    this.osVersion = '',
    this.sdkInt = 0,
  });

  final String packageName;
  final AppVersion version;

  /// Package name of the store that installed the app, if known.
  final String? installer;
  final bool directSupported;
  final List<String> abis;
  final String osVersion;

  /// Android API level, 0 elsewhere.
  final int sdkInt;
}

@immutable
class UpdateState {
  const UpdateState({
    this.status = UpdateStatus.idle,
    this.channel = UpdateChannel.auto,
    this.installed,
    this.release,
    this.mandatory = false,
    this.received = 0,
    this.total = 0,
    this.error,
    this.canRetry = false,
  });

  final UpdateStatus status;

  /// The channel in use. Stays [UpdateChannel.auto] until the first check.
  final UpdateChannel channel;
  final AppVersion? installed;

  /// Null on Google Play, which does not expose the version name.
  final AppRelease? release;
  final bool mandatory;
  final int received;
  final int total;
  final UpdateException? error;

  /// Whether a failure happened while updating, so `update()` can try again.
  final bool canRetry;

  double? get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : null;

  /// Whether there is an update the user can act on.
  bool get hasUpdate => switch (status) {
    UpdateStatus.available ||
    UpdateStatus.downloading ||
    UpdateStatus.paused ||
    UpdateStatus.ready ||
    UpdateStatus.permissionRequired ||
    UpdateStatus.installing => true,
    UpdateStatus.failed => canRetry,
    _ => false,
  };

  /// [error] is cleared unless passed again.
  UpdateState copyWith({
    UpdateStatus? status,
    UpdateChannel? channel,
    AppVersion? installed,
    AppRelease? release,
    bool? mandatory,
    int? received,
    int? total,
    UpdateException? error,
  }) => UpdateState(
    status: status ?? this.status,
    channel: channel ?? this.channel,
    installed: installed ?? this.installed,
    release: release ?? this.release,
    mandatory: mandatory ?? this.mandatory,
    received: received ?? this.received,
    total: total ?? this.total,
    error: error,
    canRetry: status == UpdateStatus.failed && hasUpdate,
  );
}

@immutable
class PlayInfo {
  const PlayInfo({
    required this.availability,
    required this.installStatus,
    this.versionCode = 0,
    this.priority = 0,
    this.immediateAllowed = false,
    this.flexibleAllowed = false,
    this.received = 0,
    this.total = 0,
  });

  // Values of com.google.android.play.core.install.model.UpdateAvailability.
  static const updateAvailable = 2;
  static const updateInProgress = 3;

  // Values of com.google.android.play.core.install.model.InstallStatus.
  static const pending = 1;
  static const downloading = 2;
  static const installing = 3;
  static const failed = 5;
  static const canceled = 6;
  static const downloaded = 11;

  final int availability;
  final int installStatus;
  final int versionCode;
  final int priority;
  final bool immediateAllowed;
  final bool flexibleAllowed;
  final int received;
  final int total;
}
