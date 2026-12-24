import 'package:flutter/foundation.dart';

import 'app_version.dart';

const _knownAbis = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];

/// Reads the ABI out of names like `app-arm64-v8a-release.apk`.
String? abiFromFileName(String name) {
  for (final abi in _knownAbis) {
    if (name.contains(abi)) return abi;
  }
  return null;
}

/// A published version of the app.
@immutable
class AppRelease {
  const AppRelease({
    required this.version,
    this.url,
    this.sha256,
    this.size,
    this.notes,
    this.mandatory = false,
    this.minVersion,
    this.minSdk,
    this.headers = const {},
  });

  final AppVersion version;

  /// APK location for direct updates, store page for the App Store.
  final Uri? url;

  /// Lowercase hex digest of the APK.
  final String? sha256;

  /// APK size in bytes.
  final int? size;
  final String? notes;

  /// Blocks the app until this release is installed.
  final bool mandatory;

  /// Installed versions older than this must update.
  final AppVersion? minVersion;

  /// Lowest Android API level the APK runs on. Older devices are not offered
  /// this release.
  final int? minSdk;

  /// Sent with the APK request, but never to another host after a redirect.
  final Map<String, String> headers;

  bool isMandatoryFor(AppVersion installed) =>
      mandatory || (minVersion?.isNewerThan(installed) ?? false);

  bool isSameFileAs(AppRelease other) =>
      version == other.version && sha256 == other.sha256;

  Map<String, dynamic> toJson() => {
    'version': '$version',
    if (url != null) 'url': '$url',
    'sha256': ?sha256,
    'size': ?size,
    'notes': ?notes,
    'mandatory': mandatory,
    if (minVersion != null) 'min_version': '$minVersion',
    'min_sdk': ?minSdk,
  };

  /// Parses the manifest format described in the README.
  ///
  /// Relative URLs resolve against [base]. [abis] is the device's supported
  /// ABI list in order of preference. Throws [FormatException] when invalid.
  static AppRelease fromJson(
    Map<String, dynamic> json, {
    Uri? base,
    List<String> abis = const [],
    String languageCode = 'en',
  }) {
    final version = AppVersion.tryParse('${json['version'] ?? ''}');
    if (version == null) {
      throw const FormatException('Manifest has no valid "version"');
    }

    var file = json;
    if (json['apks'] case final Map<String, dynamic> apks) {
      final match = [
        ...abis,
        'universal',
      ].map((abi) => apks[abi]).whereType<Map<String, dynamic>>();
      if (match.isNotEmpty) {
        file = match.first;
      } else if (json['url'] == null && abis.isNotEmpty) {
        throw FormatException('Manifest has no APK for $abis');
      }
    }

    final rawUrl = '${file['url'] ?? ''}'.trim();
    final sha = '${file['sha256'] ?? ''}'.trim().toLowerCase();
    if (sha.isNotEmpty && !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw const FormatException('Manifest "sha256" is not a SHA-256 digest');
    }
    final size = file['size'];
    final rawMinVersion = '${json['min_version'] ?? ''}'.trim();
    final minVersion = AppVersion.tryParse(rawMinVersion);
    if (rawMinVersion.isNotEmpty && minVersion == null) {
      throw const FormatException('Manifest "min_version" is not a version');
    }
    final rawMinSdk = '${file['min_sdk'] ?? json['min_sdk'] ?? ''}'.trim();
    final minSdk = int.tryParse(rawMinSdk);
    if (rawMinSdk.isNotEmpty && minSdk == null) {
      throw const FormatException('Manifest "min_sdk" is not an API level');
    }

    return AppRelease(
      version: version,
      url: rawUrl.isEmpty ? null : (base?.resolve(rawUrl) ?? Uri.parse(rawUrl)),
      sha256: sha.isEmpty ? null : sha,
      size: size is num && size > 0 ? size.toInt() : null,
      notes: _notes(json['notes'], languageCode),
      mandatory: json['mandatory'] == true,
      minVersion: minVersion,
      minSdk: minSdk,
    );
  }

  static String? _notes(Object? raw, String languageCode) {
    final text = switch (raw) {
      final Map<String, dynamic> map when map.isNotEmpty =>
        map[languageCode] ?? map['en'] ?? map.values.first,
      final List<dynamic> lines => lines.map((line) => '• $line').join('\n'),
      Map<String, dynamic>() => null,
      _ => raw,
    };
    if (text is List) return _notes(text, languageCode);
    final value = '${text ?? ''}'.trim();
    return value.isEmpty ? null : value;
  }
}
