import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart' as crypto;

import 'http.dart';
import 'models.dart';
import 'native.dart';
import 'release.dart';

class DownloadCancelled implements Exception {
  const DownloadCancelled();
}

class DownloadToken {
  HttpClient? _client;
  bool cancelled = false;

  void cancel() {
    cancelled = true;
    _client?.close(force: true);
  }
}

typedef SavedDownload = ({AppRelease release, String? apk, int partial});

/// Downloads one APK at a time into the plugin's own directory, keeping enough
/// metadata next to it to resume after the process dies.
class ApkDownloader {
  ApkDownloader({
    required this.native,
    required this.httpClient,
    this.allowHttp = false,
    this.idleTimeout = const Duration(seconds: 30),
  });

  final NativeBridge native;
  final HttpClientFactory httpClient;
  final bool allowHttp;
  final Duration idleTimeout;

  static const _margin = 20 * 1024 * 1024;

  Future<({File apk, File part, File meta})> _files() async {
    final dir = await native.directory();
    await Directory(dir).create(recursive: true);
    return (
      apk: File('$dir/update.apk'),
      part: File('$dir/update.apk.part'),
      meta: File('$dir/update.json'),
    );
  }

  /// Returns what an earlier session left behind, dropping anything unusable.
  Future<SavedDownload?> restore() async {
    final files = await _files();
    final meta = await _readMeta(files.meta);
    if (meta == null) {
      await clear();
      return null;
    }
    final release = AppRelease.fromJson(
      meta['release'] as Map<String, dynamic>,
    );
    if (await files.apk.exists()) {
      // The checksum was verified before the rename, so a cheap check is enough.
      if (await native.validateApk(files.apk.path) == null) {
        return (release: release, apk: files.apk.path, partial: 0);
      }
    } else if (await files.part.exists()) {
      final length = await files.part.length();
      if (length > 0) return (release: release, apk: null, partial: length);
    }
    await clear();
    return null;
  }

  Future<void> clear() async {
    final files = await _files();
    for (final file in [files.meta, files.part, files.apk]) {
      if (await file.exists()) await file.delete();
    }
  }

  /// Returns the path of the verified APK.
  Future<String> download(
    AppRelease release, {
    required DownloadToken token,
    required void Function(int received, int total) onProgress,
  }) async {
    final url = release.url;
    if (url == null) {
      throw const UpdateException(
        UpdateErrorCode.notConfigured,
        'The release has no APK url',
      );
    }
    final files = await _files();
    var meta = await _readMeta(files.meta);
    final saved = meta == null
        ? null
        : AppRelease.fromJson(meta['release'] as Map<String, dynamic>);
    if (saved == null || !saved.isSameFileAs(release)) {
      await clear();
      meta = null;
    }

    // Without a validator or checksum, a file replaced on the server would be
    // spliced onto the old bytes without anyone noticing.
    final validator = meta?['validator'] as String?;
    final canResume = validator != null || release.sha256 != null;
    var offset = canResume && await files.part.exists()
        ? await files.part.length()
        : 0;
    final size = release.size ?? meta?['size'] as int?;
    if (size != null && offset > size) offset = 0;

    await _checkSpace(size, offset);

    // Interrupted between the last byte and the end of verification.
    if (size != null && offset == size) {
      onProgress(offset, size);
      return _finish(files.part, files.apk, release, offset, token);
    }

    final client = httpClient();
    token._client = client;
    try {
      if (token.cancelled) throw const DownloadCancelled();
      var response = await _open(client, release, offset, validator);
      if (offset > 0 && !_resumesAt(response, offset)) {
        offset = 0;
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>().timeout(idleTimeout);
          response = await _open(client, release, 0, null);
        }
      }
      final expected = offset > 0 ? HttpStatus.partialContent : HttpStatus.ok;
      if (response.statusCode != expected) {
        throw UpdateException(
          UpdateErrorCode.server,
          'HTTP ${response.statusCode}',
        );
      }
      if (response.headers.contentType?.mimeType == 'text/html') {
        throw const UpdateException(
          UpdateErrorCode.invalidFile,
          'The server sent a web page instead of an APK',
        );
      }

      final total = response.contentLength > 0
          ? offset + response.contentLength
          : (release.size ?? 0);
      if (release.size == null && total > 0) await _checkSpace(total, offset);
      await _writeMeta(files.meta, release, _validatorOf(response), total);
      final received = await _write(
        response,
        files.part,
        offset,
        total,
        token,
        onProgress,
      );
      if (received < total) {
        throw const UpdateException(
          UpdateErrorCode.network,
          'Connection closed early',
        );
      }
      return await _finish(files.part, files.apk, release, received, token);
    } catch (_) {
      // Closing the client surfaces as a random I/O error.
      if (token.cancelled) throw const DownloadCancelled();
      rethrow;
    } finally {
      token._client = null;
      client.close(force: true);
    }
  }

  Future<String> _finish(
    File part,
    File apk,
    AppRelease release,
    int length,
    DownloadToken token,
  ) async {
    await _verify(part, release, length);
    if (token.cancelled) throw const DownloadCancelled();

    await part.rename(apk.path);
    final invalid = await native.validateApk(apk.path);
    if (invalid != null) {
      await clear();
      // Android cannot parse an APK with a higher minSdk. When the checksum
      // matched, the file is intact and downloading it again will not help.
      final unsupported =
          invalid == UpdateErrorCode.invalidFile.name && release.sha256 != null;
      throw nativeError(
        unsupported ? UpdateErrorCode.incompatible.name : invalid,
      );
    }
    return apk.path;
  }

  // The system installer stages its own copy, hence the size counted twice.
  Future<void> _checkSpace(int? size, int offset) async {
    final free = await native.freeBytes();
    final needed = (size ?? 0) * 2 - offset + _margin;
    if (free >= 0 && free < needed) {
      throw UpdateException(
        UpdateErrorCode.storageFull,
        'Needs $needed bytes, $free available',
      );
    }
  }

  Future<HttpClientResponse> _open(
    HttpClient client,
    AppRelease release,
    int offset,
    String? validator,
  ) => openGet(
    client,
    release.url!,
    headers: release.headers,
    requestHeaders: {
      // Gzip would make content-length and byte ranges meaningless.
      'accept-encoding': 'identity',
      if (offset > 0) 'range': 'bytes=$offset-',
      if (offset > 0) 'if-range': ?validator,
    },
    allowHttp: allowHttp,
  );

  static bool _resumesAt(HttpClientResponse response, int offset) =>
      response.statusCode == HttpStatus.partialContent &&
      (response.headers.value('content-range') ?? '').startsWith(
        'bytes $offset-',
      );

  static String? _validatorOf(HttpClientResponse response) {
    final etag = response.headers.value('etag');
    if (etag != null && !etag.startsWith('W/')) return etag;
    return response.headers.value('last-modified');
  }

  Future<int> _write(
    HttpClientResponse response,
    File part,
    int offset,
    int total,
    DownloadToken token,
    void Function(int received, int total) onProgress,
  ) async {
    var received = offset;
    onProgress(received, total);
    final file = await part.open(
      mode: offset > 0 ? FileMode.append : FileMode.write,
    );
    final clock = Stopwatch()..start();
    var nextReport = 0;
    try {
      await for (final chunk in response.timeout(idleTimeout)) {
        if (token.cancelled) throw const DownloadCancelled();
        await file.writeFrom(chunk);
        received += chunk.length;
        if (clock.elapsedMilliseconds >= nextReport) {
          nextReport = clock.elapsedMilliseconds + 100;
          onProgress(received, total);
        }
      }
      await file.flush();
    } finally {
      await file.close();
    }
    onProgress(received, total);
    return received;
  }

  Future<void> _verify(File part, AppRelease release, int length) async {
    Future<Never> reject(UpdateErrorCode code, String detail) async {
      await clear();
      throw UpdateException(code, detail);
    }

    if (release.size != null && length != release.size) {
      await reject(
        UpdateErrorCode.invalidFile,
        'Expected ${release.size} bytes, got $length',
      );
    }
    final reader = await part.open();
    final magic = await reader.read(4);
    await reader.close();
    if (magic.length < 4 || magic[0] != 0x50 || magic[1] != 0x4B) {
      await reject(UpdateErrorCode.invalidFile, 'Not an APK');
    }
    final expected = release.sha256;
    if (expected != null) {
      final path = part.path;
      final actual = await Isolate.run(
        () async => '${await crypto.sha256.bind(File(path).openRead()).first}',
      );
      if (actual != expected) {
        await reject(UpdateErrorCode.checksumMismatch, 'Got $actual');
      }
    }
  }

  Future<Map<String, dynamic>?> _readMeta(File file) async {
    try {
      final json = jsonDecode(await file.readAsString());
      AppRelease.fromJson(json['release'] as Map<String, dynamic>);
      return json as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeMeta(
    File file,
    AppRelease release,
    String? validator,
    int total,
  ) => file.writeAsString(
    jsonEncode({
      'release': release.toJson(),
      'validator': ?validator,
      if (total > 0) 'size': total,
    }),
    flush: true,
  );
}
