import 'package:flutter/services.dart';

import 'app_version.dart';
import 'models.dart';

typedef PlayListener =
    void Function(int installStatus, int received, int total);

/// Thin wrapper over the method channel. Tests replace it with a fake.
class NativeBridge {
  NativeBridge();

  static const _channel = MethodChannel('in_app_update_all');

  void setPlayListener(PlayListener? listener) {
    _channel.setMethodCallHandler(
      listener == null
          ? null
          : (call) async {
              if (call.method != 'playState') return;
              final args = call.arguments as Map;
              listener(
                args['installStatus'] as int,
                args['received'] as int,
                args['total'] as int,
              );
            },
    );
  }

  Future<AppInfo> info() async {
    final map = (await _channel.invokeMapMethod<String, dynamic>('info'))!;
    final version = AppVersion.tryParse('${map['version']}');
    return AppInfo(
      packageName: map['packageName'] as String,
      version: AppVersion(
        version?.core ?? const [0],
        preRelease: version?.preRelease ?? const [],
        build: int.tryParse('${map['build']}'),
      ),
      installer: map['installer'] as String?,
      directSupported: map['directSupported'] == true,
      abis: (map['abis'] as List).cast<String>(),
      osVersion: '${map['osVersion']}',
      sdkInt: map['sdkInt'] as int? ?? 0,
    );
  }

  Future<String?> getPref(String key) =>
      _channel.invokeMethod<String>('getPref', {'key': key});

  Future<void> setPref(String key, String value) =>
      _channel.invokeMethod('setPref', {'key': key, 'value': value});

  Future<String> directory() async =>
      (await _channel.invokeMethod<String>('directory'))!;

  /// Returns -1 when unknown.
  Future<int> freeBytes() async =>
      await _channel.invokeMethod<int>('freeBytes') ?? -1;

  Future<bool> canInstall() async =>
      await _channel.invokeMethod<bool>('canInstall') ?? false;

  Future<bool> openInstallSettings() async =>
      await _channel.invokeMethod<bool>('openInstallSettings') ?? false;

  /// Returns null when valid, otherwise an [UpdateErrorCode] name.
  Future<String?> validateApk(String path) =>
      _channel.invokeMethod<String>('validateApk', {'path': path});

  /// Returns null once the installer is open, `permissionRequired`, or an
  /// [UpdateErrorCode] name.
  Future<String?> installApk(String path) =>
      _channel.invokeMethod<String>('installApk', {'path': path});

  Future<PlayInfo> playCheck() async {
    final map = (await _channel.invokeMapMethod<String, dynamic>('playCheck'))!;
    return PlayInfo(
      availability: map['availability'] as int,
      installStatus: map['installStatus'] as int,
      versionCode: map['versionCode'] as int,
      priority: map['priority'] as int,
      immediateAllowed: map['immediateAllowed'] as bool,
      flexibleAllowed: map['flexibleAllowed'] as bool,
      received: map['received'] as int,
      total: map['total'] as int,
    );
  }

  /// Returns the activity result: -1 accepted, 0 declined, 1 failed.
  Future<int> playStart({required bool immediate}) async =>
      await _channel.invokeMethod<int>('playStart', {'immediate': immediate}) ??
      1;

  Future<void> playComplete() => _channel.invokeMethod('playComplete');

  Future<bool> openUrl(String url) async =>
      await _channel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;

  Future<bool> openStoreSheet(String appId, String url) async =>
      await _channel.invokeMethod<bool>('openStoreSheet', {
        'appId': appId,
        'url': url,
      }) ??
      false;
}

UpdateException nativeError(String code) => UpdateException(
  UpdateErrorCode.values.asNameMap()[code] ?? UpdateErrorCode.unknown,
  code,
);
