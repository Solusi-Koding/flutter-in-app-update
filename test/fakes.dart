import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update_all/in_app_update_all.dart';
import 'package:in_app_update_all/src/models.dart' show PlayInfo;
import 'package:in_app_update_all/src/native.dart';

class FakeNative extends NativeBridge {
  FakeNative({
    String version = '1.0.0+1',
    this.directSupported = true,
    this.installer,
    String? directory,
  }) : version = AppVersion.tryParse(version)!,
       _directory = directory;

  AppVersion version;
  bool directSupported;
  String? installer;
  final String? _directory;

  int sdkInt = 35;
  int free = -1;
  bool allowed = true;
  String? invalid;
  String? installError;
  final prefs = <String, String>{};
  final installed = <String>[];
  final opened = <String>[];
  int settingsOpened = 0;

  PlayInfo play = const PlayInfo(availability: 1, installStatus: 0);
  PlatformException? playError;
  int playResult = -1;
  final playStarts = <bool>[];
  int completed = 0;
  PlayListener? listener;

  @override
  void setPlayListener(PlayListener? listener) => this.listener = listener;

  @override
  Future<AppInfo> info() async => AppInfo(
    packageName: 'com.example.app',
    version: version,
    installer: installer,
    directSupported: directSupported,
    abis: const ['arm64-v8a', 'armeabi-v7a'],
    osVersion: '17.0',
    sdkInt: sdkInt,
  );

  @override
  Future<String?> getPref(String key) async => prefs[key];

  @override
  Future<void> setPref(String key, String value) async => prefs[key] = value;

  @override
  Future<String> directory() async => _directory!;

  @override
  Future<int> freeBytes() async => free;

  @override
  Future<bool> canInstall() async => allowed;

  @override
  Future<bool> openInstallSettings() async {
    settingsOpened++;
    return true;
  }

  @override
  Future<String?> validateApk(String path) async => invalid;

  @override
  Future<String?> installApk(String path) async {
    if (!allowed) return 'permissionRequired';
    if (installError != null) return installError;
    installed.add(path);
    return null;
  }

  @override
  Future<PlayInfo> playCheck() async {
    if (playError != null) throw playError!;
    return play;
  }

  @override
  Future<int> playStart({required bool immediate}) async {
    playStarts.add(immediate);
    return playResult;
  }

  @override
  Future<void> playComplete() async => completed++;

  @override
  Future<bool> openUrl(String url) async {
    opened.add(url);
    return true;
  }

  @override
  Future<bool> openStoreSheet(String appId, String url) => openUrl(url);
}

final apkBytes = [
  0x50,
  0x4B,
  0x03,
  0x04,
  ...List.generate(300000, (i) => i % 251),
];
final apkSha = '${sha256.convert(apkBytes)}';

/// Serves [apkBytes] with range support and knobs for misbehaving.
class ApkServer {
  ApkServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<ApkServer> start() async =>
      ApkServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  List<int> body = apkBytes;
  String etag = '"v1"';
  bool ranges = true;

  /// Sends a wrong start offset for partial responses.
  bool lieAboutRange = false;

  /// Drops the connection after this many bytes, once.
  int? dropAfter;

  /// Pauses mid-body until the client goes away.
  bool stall = false;
  String? redirectTo;
  final requests = <({String path, String? range, String? auth})>[];

  Uri get url => Uri.parse('http://127.0.0.1:${_server.port}/app.apk');

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final range = request.headers.value('range');
    requests.add((
      path: request.uri.path,
      range: range,
      auth: request.headers.value('authorization'),
    ));
    final response = request.response;
    try {
      if (redirectTo != null) {
        response.statusCode = 302;
        response.headers.set('location', redirectTo!);
        return await response.close();
      }
      var start = 0;
      final ifRange = request.headers.value('if-range');
      if (range != null && ranges && (ifRange == null || ifRange == etag)) {
        start = int.parse(RegExp(r'\d+').stringMatch(range)!);
        response.statusCode = 206;
        final shown = lieAboutRange ? 0 : start;
        response.headers.set(
          'content-range',
          'bytes $shown-${body.length - 1}/${body.length}',
        );
      }
      response.headers.set('etag', etag);
      response.contentLength = body.length - start;
      final data = body.sublist(start);
      final drop = dropAfter;
      if (drop != null || stall) {
        dropAfter = null;
        final socket = await response.detachSocket();
        socket.add(data.sublist(0, drop ?? 100000));
        await socket.flush();
        if (!stall) await socket.close();
        return;
      }
      response.add(data);
      await response.close();
    } catch (_) {}
  }
}
