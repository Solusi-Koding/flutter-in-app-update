import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update_all/in_app_update_all.dart';
import 'package:in_app_update_all/src/models.dart' show PlayInfo;

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory dir;
  late ApkServer server;
  late FakeNative native;
  late AppRelease release;

  AppUpdater create({UpdateSource? source, bool allowHttp = true}) {
    final updater = AppUpdater(
      source: source ?? UpdateSource.custom((_) => release),
      native: native,
      allowHttp: allowHttp,
      checkInterval: Duration.zero,
    );
    addTearDown(updater.dispose);
    return updater;
  }

  AppRelease make({
    String version = '1.1.0+2',
    String? sha,
    Uri? url,
    Map<String, String> headers = const {},
  }) => AppRelease(
    version: AppVersion.tryParse(version)!,
    url: url ?? server.url,
    sha256: sha,
    headers: headers,
  );

  Future<void> until(
    AppUpdater updater,
    bool Function(UpdateState) test,
  ) async {
    final limit = DateTime.now().add(const Duration(seconds: 5));
    while (!test(updater.value)) {
      if (DateTime.now().isAfter(limit)) {
        fail('Stuck at ${updater.value.status}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<void> background() async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(state);
    }
  }

  Future<void> resume() async {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(state);
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('in_app_update_all');
    server = await ApkServer.start();
    native = FakeNative(directory: dir.path);
    release = make(sha: apkSha);
  });

  tearDown(() async {
    await server.close();
    await dir.delete(recursive: true);
  });

  group('direct', () {
    test('downloads, verifies and opens the installer', () async {
      final updater = create();
      expect((await updater.check()).status, UpdateStatus.available);
      await updater.update();
      expect(updater.value.status, UpdateStatus.installing);
      expect(await File(native.installed.single).readAsBytes(), apkBytes);
    });

    test('reports up to date', () async {
      native.version = AppVersion.tryParse('1.1.0+2')!;
      expect((await create().check()).status, UpdateStatus.upToDate);
    });

    test('pausing keeps the bytes and resuming continues', () async {
      final updater = create();
      await updater.check();
      server.stall = true;
      final running = updater.update();
      await until(updater, (state) => state.received > 0);
      updater.pause();
      await running;
      expect(updater.value.status, UpdateStatus.paused);

      server.stall = false;
      await updater.update();
      expect(server.requests.last.range, startsWith('bytes='));
      expect(updater.value.status, UpdateStatus.installing);
      expect(await File(native.installed.single).readAsBytes(), apkBytes);
    });

    test('cancelling deletes the partial file', () async {
      final updater = create();
      await updater.check();
      server.stall = true;
      final running = updater.update();
      await until(updater, (state) => state.received > 0);
      await updater.cancel();
      await running;
      expect(updater.value.status, UpdateStatus.available);
      expect(dir.listSync(), isEmpty);
    });

    test('recovers from a dropped connection', () async {
      final updater = create();
      await updater.check();
      server.dropAfter = 100000;
      await updater.update();
      expect(updater.value.status, UpdateStatus.failed);
      expect(updater.value.error!.code, UpdateErrorCode.network);

      await updater.update();
      expect(updater.value.status, UpdateStatus.installing);
      expect(await File(native.installed.single).readAsBytes(), apkBytes);
    });

    test('restarts when the file changed on the server', () async {
      release = make();
      final updater = create();
      await updater.check();
      server.dropAfter = 100000;
      await updater.update();

      server
        ..etag = '"v2"'
        ..body = [...apkBytes.take(4), ...List.filled(200000, 7)];
      await updater.update();
      expect(server.requests.last.range, isNotNull);
      expect(await File(native.installed.single).readAsBytes(), server.body);
    });

    test('restarts when the server ignores or misreports the range', () async {
      for (final setup in [
        () => server.ranges = false,
        () => server
          ..ranges = true
          ..lieAboutRange = true,
      ]) {
        native.installed.clear();
        final updater = create();
        await updater.check();
        server.dropAfter = 100000;
        await updater.update();
        setup();
        await updater.update();
        expect(await File(native.installed.single).readAsBytes(), apkBytes);
        await dir.delete(recursive: true);
        await dir.create();
      }
    });

    test('rejects a wrong checksum and leaves nothing behind', () async {
      release = make(sha: 'c' * 64);
      final updater = create();
      await updater.check();
      await updater.update();
      expect(updater.value.error!.code, UpdateErrorCode.checksumMismatch);
      expect(native.installed, isEmpty);
      expect(dir.listSync(), isEmpty);
    });

    test('maps native validation errors', () async {
      native.invalid = 'signatureMismatch';
      final updater = create();
      await updater.check();
      await updater.update();
      expect(updater.value.error!.code, UpdateErrorCode.signatureMismatch);
    });

    test('refuses to start without enough storage', () async {
      native.free = 1024;
      final updater = create();
      await updater.check();
      await updater.update();
      expect(updater.value.error!.code, UpdateErrorCode.storageFull);
      expect(server.requests, isEmpty);
    });

    test('refuses http unless allowed', () async {
      final updater = create(allowHttp: false);
      await updater.check();
      await updater.update();
      expect(updater.value.status, UpdateStatus.failed);
      expect(server.requests, isEmpty);
    });

    test('does not forward headers to another host', () async {
      final other = await ApkServer.start();
      addTearDown(other.close);
      server.redirectTo = '${other.url}';
      release = make(sha: apkSha, headers: {'authorization': 'secret'});
      final updater = create();
      await updater.check();
      await updater.update();
      expect(server.requests.single.auth, 'secret');
      expect(other.requests.single.auth, isNull);
      expect(updater.value.status, UpdateStatus.installing);
    });

    test('installs after the permission is granted', () async {
      native.allowed = false;
      final updater = create();
      await updater.check();
      await updater.update();
      expect(updater.value.status, UpdateStatus.permissionRequired);

      await updater.update();
      expect(native.settingsOpened, 1);
      await background();
      native.allowed = true;
      await resume();
      expect(updater.value.status, UpdateStatus.installing);

      // Coming back without installing means the user cancelled.
      await background();
      await resume();
      expect(updater.value.status, UpdateStatus.ready);
    });

    test('restores a finished download offline and cleans up after', () async {
      final first = create();
      await first.check();
      await first.update();

      final offline = create(
        source: UpdateSource.custom((_) => throw const SocketException('off')),
      );
      expect((await offline.check(force: false)).status, UpdateStatus.ready);

      native.version = release.version;
      expect((await create().check()).status, UpdateStatus.upToDate);
      expect(dir.listSync(), isEmpty);
    });

    test('silent failures stay silent, forced ones are reported', () async {
      final updater = create(
        source: UpdateSource.custom((_) => throw const SocketException('off')),
      );
      expect((await updater.check(force: false)).status, UpdateStatus.idle);
      final state = await updater.check();
      expect(state.status, UpdateStatus.failed);
      expect(state.hasUpdate, isFalse);
    });

    test('snoozing silences one version, never a mandatory one', () async {
      final updater = create();
      await updater.check();
      expect(await updater.shouldPrompt(), isTrue);
      await updater.snooze();
      expect(await updater.shouldPrompt(), isFalse);

      release = make(version: '1.2.0');
      await updater.check();
      expect(await updater.shouldPrompt(), isTrue);

      await updater.snooze();
      release = AppRelease(
        version: release.version,
        url: release.url,
        minVersion: AppVersion.tryParse('1.0.1'),
      );
      await updater.check();
      expect(updater.value.mandatory, isTrue);
      expect(await updater.shouldPrompt(), isTrue);
    });
  });

  group('channel', () {
    Future<UpdateChannel> resolved() async => (await create().check()).channel;

    test('follows the build and the installer', () async {
      expect(await resolved(), UpdateChannel.direct);
      native.installer = 'com.android.vending';
      expect(await resolved(), UpdateChannel.play);
      native
        ..installer = null
        ..directSupported = false;
      expect(await resolved(), UpdateChannel.play);
    });

    test('is always the App Store on iOS', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final updater = AppUpdater(
        native: native,
        appStoreCountry: 'id',
        httpClient: () => throw const SocketException('off'),
      );
      addTearDown(updater.dispose);
      final state = await updater.check();
      expect(state.channel, UpdateChannel.appStore);
      expect(state.error!.code, UpdateErrorCode.network);
    });
  });

  group('play', () {
    const available = PlayInfo(
      availability: PlayInfo.updateAvailable,
      installStatus: 0,
      versionCode: 9,
      immediateAllowed: true,
      flexibleAllowed: true,
    );

    setUp(() {
      native
        ..directSupported = false
        ..play = available;
      release = make(version: '1.0.0');
    });

    test('flexible update goes through download to restart', () async {
      final updater = create();
      expect((await updater.check()).status, UpdateStatus.available);
      await updater.update();
      expect(native.playStarts, [false]);
      native.listener!(PlayInfo.downloading, 5, 10);
      expect(updater.value.progress, 0.5);
      native.listener!(PlayInfo.downloaded, 10, 10);
      expect(updater.value.status, UpdateStatus.ready);
      await updater.update();
      expect(native.completed, 1);
    });

    test('declining returns to available and snoozes', () async {
      native.playResult = 0;
      final updater = create();
      await updater.check();
      await updater.update();
      expect(updater.value.status, UpdateStatus.available);
      expect(await updater.shouldPrompt(), isFalse);
    });

    test('priority or min_version make it immediate', () async {
      native.play = const PlayInfo(
        availability: PlayInfo.updateAvailable,
        installStatus: 0,
        priority: 5,
        immediateAllowed: true,
        flexibleAllowed: true,
      );
      final urgent = create();
      await urgent.check();
      await urgent.update();

      native.play = available;
      release = AppRelease(
        version: release.version,
        minVersion: AppVersion.tryParse('1.0.1'),
      );
      final old = create();
      await old.check();
      await old.update();
      expect(native.playStarts, [true, true]);
    });

    test('a failed flow can be retried', () async {
      native.playResult = 1;
      final updater = create();
      await updater.check();
      await updater.update();
      expect(updater.value.status, UpdateStatus.failed);
      expect(updater.value.hasUpdate, isTrue);
      native.playResult = -1;
      await updater.update();
      expect(updater.value.status, UpdateStatus.downloading);
    });

    test('reports Play errors', () async {
      native.playError = PlatformException(code: 'play', message: '-10');
      final state = await create().check();
      expect(state.error!.code, UpdateErrorCode.play);
    });
  });
}
