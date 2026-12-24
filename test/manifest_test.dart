import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('manifest'));
  tearDown(() => dir.delete(recursive: true));

  Future<ProcessResult> run(List<String> args) {
    final apk = File('${dir.path}/app-release.apk')..writeAsStringSync('PK');
    return Process.run('dart', [
      'run',
      'bin/manifest.dart',
      '--out',
      '${dir.path}/update.json',
      ...args,
      apk.path,
    ]);
  }

  test('writes the version limits', () async {
    final result = await run([
      '--version',
      '1.4.0+27',
      '--min-version',
      '1.2.0',
      '--min-sdk',
      '24',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final json =
        jsonDecode(File('${dir.path}/update.json').readAsStringSync()) as Map;
    expect(json['min_version'], '1.2.0');
    expect(json['min_sdk'], 24);
  });

  test('refuses values the app would reject', () async {
    for (final args in [
      ['--version', 'latest'],
      ['--version', '1.0.0', '--min-version', '1.x'],
      ['--version', '1.0.0', '--min-sdk', 'O'],
    ]) {
      expect((await run(args)).exitCode, 64, reason: '$args');
    }
    expect(File('${dir.path}/update.json').existsSync(), isFalse);
  });
}
