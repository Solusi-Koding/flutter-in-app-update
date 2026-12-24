import 'dart:async';

import 'app_version.dart';
import 'http.dart';
import 'models.dart';
import 'release.dart';

/// What a source may need to pick the right release for this device.
class UpdateRequest {
  const UpdateRequest({
    required this.app,
    required this.languageCode,
    required this.httpClient,
    this.allowHttp = false,
  });

  final AppInfo app;
  final String languageCode;
  final HttpClientFactory httpClient;
  final bool allowHttp;
}

/// Tells the updater what the latest release is.
///
/// Required for direct updates. On Google Play and the App Store it is
/// optional and only its `min_version` is used, to force old versions to
/// update.
abstract class UpdateSource {
  const UpdateSource();

  /// A JSON manifest on any https server, see the README for the format.
  ///
  /// Pass [parse] to read an existing endpoint that has its own shape.
  /// Returning null means there is no release.
  factory UpdateSource.json(
    String url, {
    Map<String, String> headers,
    AppRelease? Function(Map<String, dynamic> json)? parse,
  }) = _JsonSource;

  /// The latest GitHub release of a public repository, as `owner/name`.
  ///
  /// The tag is the version and the body the release notes. The APK is chosen
  /// by the ABI in its file name; [asset] narrows the candidates.
  factory UpdateSource.github(String repository, {RegExp? asset}) =
      _GitHubSource;

  /// Any other backend.
  factory UpdateSource.custom(
    FutureOr<AppRelease?> Function(UpdateRequest request) fetch,
  ) = _CustomSource;

  Future<AppRelease?> fetch(UpdateRequest request);
}

class _CustomSource extends UpdateSource {
  const _CustomSource(this._fetch);

  final FutureOr<AppRelease?> Function(UpdateRequest request) _fetch;

  @override
  Future<AppRelease?> fetch(UpdateRequest request) async => _fetch(request);
}

class _JsonSource extends UpdateSource {
  const _JsonSource(this.url, {this.headers = const {}, this.parse});

  final String url;
  final Map<String, String> headers;
  final AppRelease? Function(Map<String, dynamic> json)? parse;

  @override
  Future<AppRelease?> fetch(UpdateRequest request) async {
    final base = Uri.parse(url);
    final json = await getJson(
      request.httpClient,
      base,
      headers: headers,
      allowHttp: request.allowHttp,
    );
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Manifest is not a JSON object');
    }
    if (parse != null) return parse!(json);
    return AppRelease.fromJson(
      json,
      base: base,
      abis: request.app.abis,
      languageCode: request.languageCode,
    );
  }
}

class _GitHubSource extends UpdateSource {
  const _GitHubSource(this.repository, {this.asset});

  final String repository;
  final RegExp? asset;

  @override
  Future<AppRelease?> fetch(UpdateRequest request) async {
    final json = await getJson(
      request.httpClient,
      Uri.https('api.github.com', '/repos/$repository/releases/latest'),
      headers: const {'user-agent': 'in_app_update_all'},
    );
    return parseGitHubRelease(
      json! as Map<String, dynamic>,
      abis: request.app.abis,
      asset: asset,
    );
  }
}

AppRelease parseGitHubRelease(
  Map<String, dynamic> json, {
  required List<String> abis,
  RegExp? asset,
}) {
  final tag = '${json['tag_name']}';
  final version = RegExp(r'\d+\.\d.*').stringMatch(tag);
  final apks = [
    for (final item in (json['assets'] as List? ?? const []))
      if (item is Map<String, dynamic> &&
          '${item['name']}'.toLowerCase().endsWith('.apk') &&
          (asset?.hasMatch('${item['name']}') ?? true))
        item,
  ];

  Map<String, dynamic>? pick(String? abi) => apks
      .where((item) => abiFromFileName('${item['name']}') == abi)
      .firstOrNull;
  final file = abis.map(pick).nonNulls.firstOrNull ?? pick(null);
  if (file == null) {
    throw FormatException('Release $tag has no APK for $abis');
  }

  final digest = '${file['digest'] ?? ''}';
  return AppRelease.fromJson({
    'version': version ?? tag,
    'url': file['browser_download_url'],
    'size': file['size'],
    'notes': json['body'],
    if (digest.startsWith('sha256:')) 'sha256': digest.substring(7),
  });
}

/// Looks up the live App Store version. Returns null when the app is not
/// listed or the new version does not run on this iOS version.
Future<({AppRelease release, String appId})?> lookupAppStore(
  UpdateRequest request, {
  String? appStoreId,
  required String country,
}) async {
  final json = await getJson(
    request.httpClient,
    Uri.https('itunes.apple.com', '/lookup', {
      'id': ?appStoreId,
      if (appStoreId == null) 'bundleId': request.app.packageName,
      'country': country,
      // Apple's CDN keeps serving the previous version without this.
      't': '${DateTime.now().millisecondsSinceEpoch}',
    }),
  );
  return parseAppStoreLookup(
    json! as Map<String, dynamic>,
    osVersion: request.app.osVersion,
  );
}

({AppRelease release, String appId})? parseAppStoreLookup(
  Map<String, dynamic> json, {
  required String osVersion,
}) {
  final result = (json['results'] as List? ?? const []).firstOrNull;
  if (result is! Map<String, dynamic>) return null;
  final minimumOs = AppVersion.tryParse('${result['minimumOsVersion']}');
  final os = AppVersion.tryParse(osVersion);
  if (minimumOs != null && os != null && minimumOs.compareTo(os) > 0) {
    return null;
  }
  return (
    appId: '${result['trackId']}',
    release: AppRelease.fromJson({
      'version': result['version'],
      'url': result['trackViewUrl'],
      'notes': result['releaseNotes'],
    }),
  );
}
