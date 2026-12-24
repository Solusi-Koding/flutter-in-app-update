import 'package:flutter/foundation.dart';

/// A version such as `1.4.0`, `v1.4.0-beta.2` or `1.4.0+27`.
///
/// Follows semver precedence, then compares the build number when both sides
/// have one.
@immutable
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.core, {this.preRelease = const [], this.build});

  /// Returns null when [raw] does not start with a number.
  static AppVersion? tryParse(String raw) {
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    return AppVersion(
      [for (final part in match[1]!.split('.')) int.parse(part)],
      preRelease: match[2]?.split('.') ?? const [],
      build: int.tryParse(match[3] ?? ''),
    );
  }

  static final _pattern = RegExp(
    r'^[vV]?(\d{1,15}(?:\.\d{1,15})*)(?:-([0-9A-Za-z.-]+))?(?:\+(\d{1,15}).*)?',
  );

  final List<int> core;
  final List<String> preRelease;
  final int? build;

  @override
  int compareTo(AppVersion other) {
    final length = core.length > other.core.length
        ? core.length
        : other.core.length;
    for (var i = 0; i < length; i++) {
      final a = i < core.length ? core[i] : 0;
      final b = i < other.core.length ? other.core[i] : 0;
      if (a != b) return a.compareTo(b);
    }
    final pre = _comparePreRelease(preRelease, other.preRelease);
    if (pre != 0) return pre;
    if (build == null || other.build == null) return 0;
    return build!.compareTo(other.build!);
  }

  static int _comparePreRelease(List<String> a, List<String> b) {
    if (a.isEmpty || b.isEmpty) {
      return a.isEmpty == b.isEmpty ? 0 : (a.isEmpty ? 1 : -1);
    }
    for (var i = 0; i < a.length && i < b.length; i++) {
      final x = int.tryParse(a[i]);
      final y = int.tryParse(b[i]);
      final result = switch ((x, y)) {
        (final int x, final int y) => x.compareTo(y),
        (int(), null) => -1,
        (null, int()) => 1,
        _ => a[i].compareTo(b[i]),
      };
      if (result != 0) return result;
    }
    return a.length.compareTo(b.length);
  }

  /// Whether this release should replace [installed].
  ///
  /// `flutter build apk --split-per-abi` installs versionCode `2027` for
  /// `+27` on arm64, so that prefix is dropped when this build is below 1000.
  bool isNewerThan(AppVersion installed) {
    var local = installed;
    final code = installed.build;
    if (build != null &&
        build! < 1000 &&
        code != null &&
        code > 1000 &&
        code < 5000) {
      local = AppVersion(
        installed.core,
        preRelease: installed.preRelease,
        build: code % 1000,
      );
    }
    return compareTo(local) > 0;
  }

  @override
  bool operator ==(Object other) =>
      other is AppVersion && compareTo(other) == 0 && build == other.build;

  @override
  int get hashCode {
    final trimmed = [...core];
    while (trimmed.length > 1 && trimmed.last == 0) {
      trimmed.removeLast();
    }
    return Object.hash(
      Object.hashAll(trimmed),
      Object.hashAll(preRelease),
      build,
    );
  }

  /// The version without its build number, for display.
  String get name =>
      core.join('.') + (preRelease.isEmpty ? '' : '-${preRelease.join('.')}');

  @override
  String toString() => build == null ? name : '$name+$build';
}
