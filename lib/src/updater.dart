import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app_version.dart';
import 'downloader.dart';
import 'http.dart';
import 'models.dart';
import 'native.dart';
import 'release.dart';
import 'source.dart';

/// Checks for updates and carries them out on whichever channel the app was
/// distributed through.
///
/// Create one per app and keep it. Most apps only hand it to `AppUpdateGate`;
/// for a custom UI, listen to it and call [check] and [update].
class AppUpdater extends ChangeNotifier
    implements ValueListenable<UpdateState> {
  AppUpdater({
    this.source,
    this.channel = UpdateChannel.auto,
    this.checkInterval = const Duration(hours: 6),
    this.remindAfter = const Duration(days: 1),
    this.appStoreId,
    this.appStoreCountry,
    this.appStoreSheet = true,
    this.playImmediatePriority = 4,
    this.allowHttp = false,
    HttpClientFactory? httpClient,
    @visibleForTesting NativeBridge? native,
  }) : _httpClient = httpClient ?? defaultHttpClient,
       _native = native ?? NativeBridge();

  /// Where to read releases from. Required for direct updates.
  final UpdateSource? source;
  final UpdateChannel channel;

  /// Minimum time between automatic checks, also across restarts. Failed checks
  /// do not count, and Google Play or a mandatory update is checked every launch.
  final Duration checkInterval;

  /// How long "Later" silences the prompt for the same version.
  final Duration remindAfter;

  /// Numeric App Store id. Found through the bundle id when omitted.
  final String? appStoreId;

  /// Two-letter storefront. Defaults to the device region, then `us`.
  final String? appStoreCountry;

  /// Shows the store page inside the app instead of leaving for the App Store.
  final bool appStoreSheet;

  /// Play updates with at least this `inAppUpdatePriority` are mandatory.
  final int playImmediatePriority;

  /// Allows plain http URLs, for local testing.
  final bool allowHttp;

  final HttpClientFactory _httpClient;
  final NativeBridge _native;
  late final _downloader = ApkDownloader(
    native: _native,
    httpClient: _httpClient,
    allowHttp: allowHttp,
  );

  UpdateState _value = const UpdateState();
  bool _disposed = false;
  Future<void>? _starting;
  AppLifecycleListener? _lifecycle;
  AppInfo? _app;

  Future<UpdateState>? _checking;
  bool _checkingForced = false;
  DateTime? _lastCheck;

  DownloadToken? _token;
  bool _discard = false;
  String? _apk;

  /// The release was read from disk, without the headers its source may add.
  bool _fromDisk = false;
  bool _awaitingPermission = false;
  bool _updating = false;

  PlayInfo? _play;
  String? _storeAppId;

  /// Whether to open the installer as soon as the download finishes.
  bool installWhenReady = true;

  @override
  UpdateState get value => _value;

  void _set(UpdateState next) {
    if (_disposed) return;
    _value = next;
    notifyListeners();
  }

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _start() => _starting ??= _init().catchError((Object error) {
    _starting = null;
    throw error;
  });

  Future<void> _init() async {
    final app = _app = await _native.info();
    final resolved = _resolveChannel(app);
    _set(UpdateState(channel: resolved, installed: app.version));
    if (resolved == UpdateChannel.play) _native.setPlayListener(_onPlayState);
    try {
      await _recall(app, resolved);
    } catch (error) {
      debugPrint('in_app_update_all: could not read the last check: $error');
    }
    if (resolved == UpdateChannel.direct) {
      try {
        await _restore();
      } catch (error) {
        debugPrint('in_app_update_all: could not restore download: $error');
      }
    }
    _lifecycle ??= AppLifecycleListener(onResume: _onResume);
  }

  /// Brings back the last result, so a forced update stays forced offline.
  Future<void> _recall(AppInfo app, UpdateChannel channel) async {
    final raw = await _native.getPref('last_check');
    if (raw == null) return;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    if (json['installed'] != '${app.version}' ||
        json['channel'] != channel.name) {
      return;
    }
    final mandatory = json['mandatory'] == true;
    final play = channel == UpdateChannel.play;
    // Play tracks downloads on its own, and a forced update may have been
    // withdrawn, so neither waits for the interval.
    if (!play && !mandatory) {
      final at = DateTime.fromMillisecondsSinceEpoch(json['at'] as int);
      if (!at.isAfter(DateTime.now())) _lastCheck = at;
    }
    final release = switch (json['release']) {
      final Map<String, dynamic> saved => AppRelease.fromJson(saved),
      _ => null,
    };
    if (play ? !mandatory : release == null) return;
    _storeAppId = json['appId'] as String?;
    _fromDisk = true;
    _set(
      _value.copyWith(
        status: UpdateStatus.available,
        release: release,
        mandatory: mandatory,
        total: release?.size,
      ),
    );
  }

  Future<void> _remember(UpdateState state) async {
    try {
      await _native.setPref(
        'last_check',
        jsonEncode({
          'at': DateTime.now().millisecondsSinceEpoch,
          'installed': '${_app!.version}',
          'channel': state.channel.name,
          if (state.hasUpdate) ...{
            'mandatory': state.mandatory,
            'release': ?state.release?.toJson(),
            'appId': ?_storeAppId,
          },
        }),
      );
    } catch (error) {
      debugPrint('in_app_update_all: could not save the check: $error');
    }
  }

  UpdateChannel _resolveChannel(AppInfo app) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return UpdateChannel.appStore;
    }
    if (channel == UpdateChannel.direct || channel == UpdateChannel.play) {
      return channel;
    }
    if (app.directSupported && app.installer != 'com.android.vending') {
      return UpdateChannel.direct;
    }
    if (kDebugMode && source != null && !app.directSupported) {
      debugPrint(
        'in_app_update_all: using Google Play. For direct APK updates set '
        'inAppUpdate.channel=auto in android/gradle.properties and rebuild.',
      );
    }
    return UpdateChannel.play;
  }

  Future<void> _restore() async {
    final saved = await _downloader.restore();
    if (saved == null) return;
    final release = saved.release;
    final known = _value.release;
    if (!release.version.isNewerThan(_app!.version) ||
        (known?.version.isNewerThan(release.version) ?? false)) {
      await _downloader.clear();
      return;
    }
    _apk = saved.apk;
    _fromDisk = true;
    _set(
      _value.copyWith(
        status: saved.apk == null ? UpdateStatus.paused : UpdateStatus.ready,
        release: release,
        mandatory: known?.isSameFileAs(release) ?? false
            ? _value.mandatory
            : release.isMandatoryFor(_app!.version),
        received: saved.partial,
        total: release.size ?? 0,
      ),
    );
  }

  /// Looks for an update and returns the resulting state. Never throws.
  ///
  /// With [force] false the call respects [checkInterval] and failures leave
  /// the state untouched, which suits checks the user did not ask for.
  Future<UpdateState> check({bool force = true}) async {
    if (!_supported) return _value;
    final running = _checking;
    if (running != null) {
      final result = await running;
      if (!force || _checkingForced) return result;
    }
    _checkingForced = force;
    return _checking ??= _check(force).whenComplete(() => _checking = null);
  }

  Future<UpdateState> _check(bool force) async {
    try {
      await _start();
    } catch (error) {
      if (force) _fail(error);
      return _value;
    }
    if (_busy) return _value;
    final last = _lastCheck;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < checkInterval) {
      return _value;
    }

    final before = _value;
    if (force) _set(before.copyWith(status: UpdateStatus.checking));
    try {
      final next = switch (before.channel) {
        UpdateChannel.play => await _checkPlay(before),
        UpdateChannel.appStore => await _checkAppStore(before),
        _ => await _checkDirect(before),
      };
      _lastCheck = DateTime.now();
      if (!_busy) _set(next);
      await _remember(next);
    } catch (error) {
      debugPrint('in_app_update_all: check failed: $error');
      if (_busy) return _value;
      if (force && !before.hasUpdate) {
        _fail(error, from: before);
      } else {
        _set(before);
      }
    }
    return _value;
  }

  bool get _busy =>
      _token != null ||
      _updating ||
      _value.status == UpdateStatus.downloading ||
      _value.status == UpdateStatus.installing;

  UpdateRequest get _request => UpdateRequest(
    app: _app!,
    languageCode:
        WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    httpClient: _httpClient,
    allowHttp: allowHttp,
  );

  Future<UpdateState> _checkDirect(UpdateState before) async {
    final source = this.source;
    if (source == null) {
      throw const UpdateException(
        UpdateErrorCode.notConfigured,
        'Direct updates need a source',
      );
    }
    if (!_app!.directSupported) {
      throw const UpdateException(
        UpdateErrorCode.notConfigured,
        'This build cannot install APKs. Set inAppUpdate.channel in '
        'android/gradle.properties',
      );
    }
    final installed = _app!.version;
    final release = await source.fetch(_request);
    if (release == null ||
        !release.version.isNewerThan(installed) ||
        await _isIncompatible(release)) {
      if (!_busy) {
        _apk = null;
        await _downloader.clear();
      }
      return _fresh(UpdateStatus.upToDate);
    }

    _fromDisk = false;
    final mandatory = release.isMandatoryFor(installed);
    final keepsFile =
        before.release?.isSameFileAs(release) == true &&
        (_apk != null || before.status == UpdateStatus.paused);
    if (keepsFile) {
      return before.copyWith(
        status: before.status == UpdateStatus.failed
            ? UpdateStatus.ready
            : null,
        release: release,
        mandatory: mandatory,
      );
    }
    _apk = null;
    return UpdateState(
      status: UpdateStatus.available,
      channel: before.channel,
      installed: installed,
      release: release,
      mandatory: mandatory,
      total: release.size ?? 0,
    );
  }

  String _incompatibleId(AppRelease release) =>
      '${release.version}|${release.sha256}|${_app!.sdkInt}';

  /// Offering an APK this Android version cannot install would download it over
  /// and over, and lock the user out when the update is mandatory.
  Future<bool> _isIncompatible(AppRelease release) async {
    if ((release.minSdk ?? 0) > _app!.sdkInt && _app!.sdkInt > 0) return true;
    return await _native.getPref('incompatible') == _incompatibleId(release);
  }

  Future<void> _markIncompatible(AppRelease release) async {
    try {
      await _native.setPref('incompatible', _incompatibleId(release));
    } catch (error) {
      debugPrint('in_app_update_all: could not save the result: $error');
    }
    await _remember(_fresh(UpdateStatus.upToDate));
    _set(_value.copyWith(mandatory: false));
  }

  UpdateState _fresh(UpdateStatus status) => UpdateState(
    status: status,
    channel: _value.channel,
    installed: _app!.version,
  );

  /// Stores cannot mark a release as required, so the manifest's `min_version`
  /// does it. A failing manifest must not hide the store's own update.
  Future<bool> _belowMinimum() async {
    try {
      final minimum = (await source?.fetch(_request))?.minVersion;
      await _native.setPref('min_version', '${minimum ?? ''}');
      return minimum?.isNewerThan(_app!.version) ?? false;
    } catch (error) {
      debugPrint('in_app_update_all: could not read min_version: $error');
      final saved = await _native.getPref('min_version') ?? '';
      return AppVersion.tryParse(saved)?.isNewerThan(_app!.version) ?? false;
    }
  }

  Future<UpdateState> _checkAppStore(UpdateState before) async {
    final region =
        appStoreCountry ??
        WidgetsBinding.instance.platformDispatcher.locale.countryCode ??
        'us';
    var found = await lookupAppStore(
      _request,
      appStoreId: appStoreId,
      country: region,
    );
    if (found == null && appStoreCountry == null && region != 'us') {
      found = await lookupAppStore(
        _request,
        appStoreId: appStoreId,
        country: 'us',
      );
    }
    // Compared by name only: the lookup API has no build number.
    if (found == null || !found.release.version.isNewerThan(_app!.version)) {
      return _fresh(UpdateStatus.upToDate);
    }
    _storeAppId = found.appId;
    return _fresh(
      UpdateStatus.available,
    ).copyWith(release: found.release, mandatory: await _belowMinimum());
  }

  Future<UpdateState> _checkPlay(UpdateState before) async {
    final info = _play = await _native.playCheck();
    if (info.installStatus == PlayInfo.downloaded) {
      return before.copyWith(status: UpdateStatus.ready);
    }
    if (info.availability == PlayInfo.updateInProgress) {
      final downloading =
          info.installStatus == PlayInfo.pending ||
          info.installStatus == PlayInfo.downloading;
      // Anything else is an immediate update that was interrupted, which Play
      // expects the app to start again.
      return before.copyWith(
        status: downloading ? UpdateStatus.downloading : UpdateStatus.available,
        mandatory: downloading ? null : true,
        received: info.received,
        total: info.total,
      );
    }
    if (info.availability != PlayInfo.updateAvailable) {
      return _fresh(UpdateStatus.upToDate);
    }
    return _fresh(UpdateStatus.available).copyWith(
      mandatory:
          info.priority >= playImmediatePriority || await _belowMinimum(),
    );
  }

  /// Performs the next step for the current state: download and install,
  /// resume, ask for permission, start the Play flow, or open the App Store.
  ///
  /// Never throws; problems end up in [UpdateState.error].
  Future<void> update() async {
    if (_updating || _token != null || !_value.hasUpdate) return;
    _updating = true;
    try {
      switch (_value.channel) {
        case UpdateChannel.play:
          await _updatePlay();
        case UpdateChannel.appStore:
          await _openAppStore();
        case UpdateChannel.direct || UpdateChannel.auto:
          await _updateDirect();
      }
    } catch (error) {
      final release = _value.release;
      if (release != null &&
          error is UpdateException &&
          error.code == UpdateErrorCode.incompatible) {
        await _markIncompatible(release);
      }
      _fail(error);
    } finally {
      _updating = false;
    }
  }

  Future<void> _updateDirect() async {
    if (_value.status == UpdateStatus.permissionRequired) {
      _awaitingPermission = true;
      if (!await _native.openInstallSettings()) {
        throw const UpdateException(UpdateErrorCode.installerUnavailable);
      }
      return;
    }
    if (_apk == null) {
      installWhenReady = true;
      if (!await _download()) return;
      // Android ignores activities started from the background.
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      final foreground =
          lifecycle == null || lifecycle == AppLifecycleState.resumed;
      if (!installWhenReady || !foreground) return;
    }
    await _install();
  }

  Future<bool> _download() async {
    final before = _value;
    final token = _token = DownloadToken();
    _discard = false;
    _set(_value.copyWith(status: UpdateStatus.downloading));
    try {
      if (_fromDisk && !await _refresh(before)) return false;
      if (token.cancelled) throw const DownloadCancelled();
      _apk = await _downloader.download(
        _value.release!,
        token: token,
        onProgress: (received, total) => _set(
          _value.copyWith(
            status: UpdateStatus.downloading,
            received: received,
            total: total,
          ),
        ),
      );
      _set(_value.copyWith(status: UpdateStatus.ready));
      return true;
    } on DownloadCancelled {
      if (_discard) await _downloader.clear();
      _set(
        _value.copyWith(
          status: _discard ? UpdateStatus.available : UpdateStatus.paused,
          received: _discard ? 0 : null,
        ),
      );
      return false;
    } finally {
      _token = null;
    }
  }

  /// Fetches the release again before downloading one read from disk. Returns
  /// false when it is gone; an unreachable source is left to the download.
  Future<bool> _refresh(UpdateState before) async {
    final UpdateState next;
    try {
      next = await _checkDirect(before);
    } catch (error) {
      debugPrint('in_app_update_all: could not refresh the release: $error');
      return true;
    }
    await _remember(next);
    if (!next.hasUpdate) {
      await _downloader.clear();
      _set(next);
      return false;
    }
    _set(next.copyWith(status: UpdateStatus.downloading));
    return true;
  }

  Future<void> _install() async {
    final error = await _native.installApk(_apk!);
    if (error == null) {
      _set(_value.copyWith(status: UpdateStatus.installing));
    } else if (error == 'permissionRequired') {
      _set(_value.copyWith(status: UpdateStatus.permissionRequired));
    } else {
      if (error != UpdateErrorCode.installerUnavailable.name) {
        _apk = null;
        await _downloader.clear();
      }
      throw nativeError(error);
    }
  }

  Future<void> _updatePlay() async {
    if (_value.status == UpdateStatus.ready) {
      _set(_value.copyWith(status: UpdateStatus.installing));
      await _native.playComplete();
      return;
    }
    final info = _play = await _native.playCheck();
    final inProgress = info.availability == PlayInfo.updateInProgress;
    if (!info.immediateAllowed && !info.flexibleAllowed && !inProgress) {
      await openStorePage();
      return;
    }
    final immediate =
        inProgress ||
        !info.flexibleAllowed ||
        (_value.mandatory && info.immediateAllowed);
    final result = await _native.playStart(immediate: immediate);
    if (result == 0) {
      _set(_value.copyWith(status: UpdateStatus.available));
      if (!_value.mandatory) await snooze();
    } else if (result != -1) {
      throw const UpdateException(
        UpdateErrorCode.play,
        'Play could not start the update',
      );
    } else if (immediate) {
      _set(_value.copyWith(status: UpdateStatus.installing));
    } else if (_value.status != UpdateStatus.ready) {
      _set(_value.copyWith(status: UpdateStatus.downloading));
    }
  }

  void _onPlayState(int installStatus, int received, int total) {
    final next = switch (installStatus) {
      PlayInfo.pending || PlayInfo.downloading => _value.copyWith(
        status: UpdateStatus.downloading,
        received: received,
        total: total,
      ),
      PlayInfo.downloaded => _value.copyWith(status: UpdateStatus.ready),
      PlayInfo.installing => _value.copyWith(status: UpdateStatus.installing),
      PlayInfo.canceled => _value.copyWith(status: UpdateStatus.available),
      PlayInfo.failed => _value.copyWith(
        status: UpdateStatus.failed,
        error: const UpdateException(UpdateErrorCode.play, 'Install failed'),
      ),
      _ => null,
    };
    if (next != null) _set(next);
  }

  Future<void> _openAppStore() async {
    final id = _storeAppId;
    if (id == null || !appStoreSheet) return openStorePage();
    if (!await _native.openStoreSheet(id, _storeUrl)) {
      throw const UpdateException(UpdateErrorCode.installerUnavailable);
    }
  }

  String get _storeUrl => _value.channel == UpdateChannel.appStore
      ? 'itms-apps://apps.apple.com/app/id${_storeAppId ?? appStoreId}'
      : 'https://play.google.com/store/apps/details?id=${_app!.packageName}';

  /// Opens the store listing, or the APK link in a browser on direct builds.
  /// Useful as a way out when [update] fails.
  Future<void> openStorePage() async {
    if (_app == null) return;
    final url = _value.channel == UpdateChannel.direct
        ? _value.release?.url?.toString()
        : _storeUrl;
    if (url == null || !await _native.openUrl(url)) {
      _fail(const UpdateException(UpdateErrorCode.installerUnavailable));
    }
  }

  /// Stops a direct download and keeps the bytes for [update] to resume.
  void pause() => _token?.cancel();

  /// Stops a direct download and deletes everything fetched so far.
  Future<void> cancel() async {
    if (_token != null) {
      _discard = true;
      _token!.cancel();
      return;
    }
    if (_value.channel != UpdateChannel.direct || !_value.hasUpdate) return;
    _apk = null;
    await _downloader.clear();
    _set(_value.copyWith(status: UpdateStatus.available, received: 0));
  }

  String get _snoozeId =>
      _value.release?.version.toString() ?? 'play-${_play?.versionCode}';

  /// Silences automatic prompts for this version during [remindAfter].
  Future<void> snooze() => _native.setPref(
    'snooze',
    '$_snoozeId|${DateTime.now().millisecondsSinceEpoch}',
  );

  /// Whether an automatic prompt is appropriate right now.
  Future<bool> shouldPrompt() async {
    if (!_value.hasUpdate || _busy) return false;
    if (_value.mandatory) return true;
    final parts = (await _native.getPref('snooze'))?.split('|');
    if (parts == null || parts.length != 2 || parts[0] != _snoozeId) {
      return true;
    }
    final since = DateTime.fromMillisecondsSinceEpoch(
      int.tryParse(parts[1]) ?? 0,
    );
    return DateTime.now().difference(since) >= remindAfter;
  }

  Future<void> _onResume() async {
    try {
      if (_value.channel == UpdateChannel.play) {
        if (_updating || _value.status == UpdateStatus.idle) return;
        final info = await _native.playCheck();
        if (info.installStatus == PlayInfo.downloaded) {
          _set(_value.copyWith(status: UpdateStatus.ready));
        } else if (_value.status == UpdateStatus.installing) {
          _set(_value.copyWith(status: UpdateStatus.available));
        }
        return;
      }
      if (_awaitingPermission) {
        _awaitingPermission = false;
        if (await _native.canInstall()) await _install();
      } else if (_value.status == UpdateStatus.installing) {
        // Still running means the user backed out of the system installer.
        _set(_value.copyWith(status: UpdateStatus.ready));
      }
    } catch (error) {
      // Play errors here come from a check the user never asked for.
      if (_value.channel == UpdateChannel.direct) _fail(error);
    }
  }

  void _fail(Object error, {UpdateState? from}) {
    final failure =
        _value.channel == UpdateChannel.play && error is! UpdateException
        ? UpdateException(UpdateErrorCode.play, '$error')
        : asUpdateException(error);
    debugPrint('in_app_update_all: $failure');
    _set(
      (from ?? _value).copyWith(status: UpdateStatus.failed, error: failure),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _token?.cancel();
    _lifecycle?.dispose();
    if (_value.channel == UpdateChannel.play) _native.setPlayListener(null);
    super.dispose();
  }

  /// The installed version, available after the first check.
  AppVersion? get installedVersion => _app?.version;

  /// The latest known release, if the channel exposes one.
  AppRelease? get release => _value.release;
}
