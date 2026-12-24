import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update_all/in_app_update_all.dart';
import 'package:in_app_update_all/src/source.dart'
    show parseAppStoreLookup, parseGitHubRelease;

AppVersion v(String raw) => AppVersion.tryParse(raw)!;

void main() {
  group('AppVersion', () {
    test('orders by core, pre-release, then build', () {
      final ordered = [
        '1.0.0-alpha',
        '1.0.0-alpha.1',
        '1.0.0-beta.2',
        '1.0.0-beta.11',
        '1.0.0',
        '1.0.1',
        '1.2',
        '1.10.0+1',
        '1.10.0+2',
        '2',
      ].map(v).toList();
      for (var i = 0; i < ordered.length - 1; i++) {
        expect(ordered[i].compareTo(ordered[i + 1]), lessThan(0), reason: '$i');
        expect(ordered[i + 1].isNewerThan(ordered[i]), isTrue, reason: '$i');
      }
    });

    test('treats missing parts as zero and ignores a missing build', () {
      expect(v('v1.2').compareTo(v('1.2.0')), 0);
      expect(v('1.2').hashCode, v('1.2.0').hashCode);
      expect(v('1.2.0').isNewerThan(v('1.2.0+9')), isFalse);
    });

    test('sees build-only updates over split-per-abi version codes', () {
      expect(v('1.0.0+14').isNewerThan(v('1.0.0+2013')), isTrue);
      expect(v('1.0.0+13').isNewerThan(v('1.0.0+2013')), isFalse);
      expect(v('1.0.0+2014').isNewerThan(v('1.0.0+2013')), isTrue);
    });

    test('rejects text without a number', () {
      expect(AppVersion.tryParse('latest'), isNull);
      expect(AppVersion.tryParse(''), isNull);
    });
  });

  group('manifest', () {
    final base = Uri.parse('https://example.com/app/update.json');

    test('resolves relative urls and reads all fields', () {
      final release = AppRelease.fromJson({
        'version': '1.4.0+27',
        'url': 'app.apk',
        'sha256': 'A' * 64,
        'size': 42,
        'notes': ['One', 'Two'],
        'min_version': '1.2.0',
      }, base: base);
      expect('${release.url}', 'https://example.com/app/app.apk');
      expect(release.sha256, 'a' * 64);
      expect(release.notes, '• One\n• Two');
      expect(release.isMandatoryFor(v('1.1.9')), isTrue);
      expect(release.isMandatoryFor(v('1.2.0')), isFalse);
    });

    test('picks the preferred ABI and falls back to universal', () {
      Map<String, dynamic> manifest(List<String> abis) => {
        'version': '2.0.0',
        'apks': {
          for (final abi in abis) abi: <String, dynamic>{'url': '$abi.apk'},
        },
      };
      String pick(List<String> abis) => AppRelease.fromJson(
        manifest(abis),
        base: base,
        abis: ['arm64-v8a', 'armeabi-v7a'],
      ).url!.pathSegments.last;
      expect(pick(['armeabi-v7a', 'arm64-v8a']), 'arm64-v8a.apk');
      expect(pick(['armeabi-v7a', 'universal']), 'armeabi-v7a.apk');
      expect(pick(['x86', 'universal']), 'universal.apk');
      expect(() => pick(['x86']), throwsFormatException);
    });

    test('localizes notes', () {
      String? notes(String language) => AppRelease.fromJson({
        'version': '1.0.0',
        'notes': <String, dynamic>{'en': 'Hello', 'id': 'Halo'},
      }, languageCode: language).notes;
      expect(notes('id'), 'Halo');
      expect(notes('fr'), 'Hello');
    });

    test('reads min_sdk and rejects malformed limits', () {
      AppRelease parse(Map<String, dynamic> extra) =>
          AppRelease.fromJson({'version': '2.0.0', 'url': 'a.apk', ...extra});
      expect(parse({'min_sdk': 26}).minSdk, 26);
      expect(parse({'min_version': '', 'min_sdk': null}).minVersion, isNull);
      expect(() => parse({'min_version': 'latest'}), throwsFormatException);
      expect(() => parse({'min_sdk': 'O'}), throwsFormatException);
    });

    test('rejects a malformed checksum instead of skipping it', () {
      expect(
        () => AppRelease.fromJson({'version': '1.0.0', 'sha256': 'nope'}),
        throwsFormatException,
      );
    });
  });

  test('GitHub release picks the APK, digest and version', () {
    final release = parseGitHubRelease(
      {
        'tag_name': 'app-v1.3.0',
        'body': 'Fixes',
        'assets': [
          {
            'name': 'app-x86_64-release.apk',
            'browser_download_url': 'https://h/x',
          },
          {
            'name': 'app-arm64-v8a-release.apk',
            'browser_download_url': 'https://h/arm',
            'size': 5,
            'digest': 'sha256:${'b' * 64}',
          },
          {'name': 'notes.txt', 'browser_download_url': 'https://h/txt'},
        ],
      },
      abis: ['arm64-v8a'],
    );
    expect('${release.version}', '1.3.0');
    expect('${release.url}', 'https://h/arm');
    expect(release.sha256, 'b' * 64);
  });

  test('App Store lookup skips releases for a newer iOS', () {
    final json = {
      'results': [
        {
          'trackId': 123,
          'version': '3.1',
          'minimumOsVersion': '17.0',
          'trackViewUrl': 'https://apps.apple.com/app/id123',
        },
      ],
    };
    expect(parseAppStoreLookup(json, osVersion: '17.2')!.appId, '123');
    expect(parseAppStoreLookup(json, osVersion: '16.4'), isNull);
    expect(parseAppStoreLookup({'results': []}, osVersion: '17'), isNull);
  });
}
