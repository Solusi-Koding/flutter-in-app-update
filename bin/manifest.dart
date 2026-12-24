import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

const _usage = '''
Writes the update manifest for one or more APKs.

  dart run in_app_update_all:manifest --base-url https://example.com/app/ build/app/outputs/flutter-apk/app-release.apk

  --base-url     Folder the APKs are served from. Omit when the manifest sits next to them.
  --out          Output file. Default: update.json
  --version      Default: version from pubspec.yaml
  --min-version  Installed versions below this are forced to update
  --min-sdk      Lowest Android API level the APKs run on (minSdk of the app)
  --notes        Release notes, or --notes-file to read them from a file
  --mandatory    Force everyone to update

Pass several APKs from a --split-per-abi build to publish one per ABI.
''';

const _abis = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];

final _version = RegExp(
  r'^[vV]?\d{1,15}(\.\d{1,15})*(-[0-9A-Za-z.-]+)?(\+\d{1,15})?$',
);

Never _exit(String message) {
  stderr.writeln('$message\n\n$_usage');
  exit(64);
}

Future<void> main(List<String> args) async {
  final options = <String, String>{};
  final apks = <File>[];
  var mandatory = false;
  const known = {
    '--base-url',
    '--out',
    '--version',
    '--min-version',
    '--min-sdk',
    '--notes',
    '--notes-file',
  };

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--help' || arg == '-h') {
      stdout.write(_usage);
      return;
    } else if (arg == '--mandatory') {
      mandatory = true;
    } else if (known.contains(arg)) {
      if (++i >= args.length) _exit('$arg needs a value');
      options[arg] = args[i];
    } else if (arg.startsWith('-')) {
      _exit('Unknown option $arg');
    } else {
      final file = File(arg);
      if (!file.existsSync()) _exit('No such file: $arg');
      apks.add(file);
    }
  }
  if (apks.isEmpty) _exit('No APK given');

  final version = options['--version'] ?? _pubspecVersion();
  for (final (name, value) in [
    ('version', version),
    ('--min-version', options['--min-version']),
  ]) {
    if (value != null && !_version.hasMatch(value)) {
      _exit('$name "$value" is not a version like 1.4.0 or 1.4.0+27');
    }
  }
  final rawMinSdk = options['--min-sdk'];
  final minSdk = int.tryParse(rawMinSdk ?? '');
  if (rawMinSdk != null && (minSdk == null || minSdk < 1)) {
    _exit('--min-sdk "$rawMinSdk" is not an API level like 24');
  }
  var base = options['--base-url'] ?? '';
  if (base.isNotEmpty && !base.endsWith('/')) base += '/';

  final files = <String, Map<String, Object>>{};
  for (final apk in apks) {
    final name = apk.uri.pathSegments.last;
    final abi = _abis.where(name.contains).firstOrNull ?? 'universal';
    if (files.containsKey(abi)) _exit('More than one APK for $abi');
    files[abi] = {
      'url': '$base${Uri.encodeComponent(name)}',
      'sha256': '${await sha256.bind(apk.openRead()).first}',
      'size': apk.lengthSync(),
    };
  }

  final notesFile = options['--notes-file'];
  final notes = notesFile == null
      ? options['--notes']
      : File(notesFile).readAsStringSync().trim();

  final manifest = {
    'version': version,
    'min_version': ?options['--min-version'],
    'min_sdk': ?minSdk,
    if (mandatory) 'mandatory': true,
    'notes': ?notes,
    if (files.length == 1 && files.containsKey('universal'))
      ...files['universal']!
    else
      'apks': files,
  };
  final out = File(options['--out'] ?? 'update.json');
  out.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(manifest)}\n',
  );
  stdout.writeln('Wrote ${out.path} for $version (${files.keys.join(', ')})');
}

String _pubspecVersion() {
  final pubspec = File('pubspec.yaml');
  final match = pubspec.existsSync()
      ? RegExp(
          r'''^version:\s*["']?([^\s"'#]+)''',
          multiLine: true,
        ).firstMatch(pubspec.readAsStringSync())
      : null;
  return match?[1] ?? _exit('No version in pubspec.yaml, pass --version');
}
