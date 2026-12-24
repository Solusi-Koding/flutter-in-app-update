import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

typedef HttpClientFactory = HttpClient Function();

HttpClient defaultHttpClient() =>
    HttpClient()..connectionTimeout = const Duration(seconds: 15);

/// GET with manual redirects: [headers] may carry credentials, so they only go
/// to the original host, and an https URL can never be downgraded to http.
Future<HttpClientResponse> openGet(
  HttpClient client,
  Uri url, {
  Map<String, String> headers = const {},
  Map<String, String> requestHeaders = const {},
  bool allowHttp = false,
  Duration timeout = const Duration(seconds: 20),
}) async {
  var target = url;
  for (var hop = 0; hop < 6; hop++) {
    if (target.scheme != 'https' && !(allowHttp && target.scheme == 'http')) {
      throw UpdateException(
        UpdateErrorCode.notConfigured,
        'Refusing non-https URL $target',
      );
    }
    final request = await client.getUrl(target).timeout(timeout);
    request.followRedirects = false;
    if (target.origin == url.origin) headers.forEach(request.headers.set);
    requestHeaders.forEach(request.headers.set);
    final response = await request.close().timeout(timeout);

    if (!const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
      return response;
    }
    final location = response.headers.value(HttpHeaders.locationHeader);
    await response.drain<void>().timeout(timeout);
    if (location == null) {
      throw const UpdateException(
        UpdateErrorCode.server,
        'Redirect without a location',
      );
    }
    target = target.resolve(location);
  }
  throw const UpdateException(UpdateErrorCode.server, 'Too many redirects');
}

Future<Object?> getJson(
  HttpClientFactory factory,
  Uri url, {
  Map<String, String> headers = const {},
  bool allowHttp = false,
  Duration timeout = const Duration(seconds: 15),
}) async {
  final client = factory();
  try {
    final response = await openGet(
      client,
      url,
      headers: headers,
      requestHeaders: const {'accept': 'application/json'},
      allowHttp: allowHttp,
      timeout: timeout,
    );
    if (response.statusCode != HttpStatus.ok) {
      throw UpdateException(
        UpdateErrorCode.server,
        'HTTP ${response.statusCode}',
      );
    }
    final body = await utf8.decodeStream(response).timeout(timeout);
    return jsonDecode(body);
  } finally {
    client.close(force: true);
  }
}

UpdateException asUpdateException(Object error) => switch (error) {
  final UpdateException e => e,
  TimeoutException() => const UpdateException(UpdateErrorCode.timeout),
  SocketException() ||
  HttpException() ||
  TlsException() => UpdateException(UpdateErrorCode.network, '$error'),
  FormatException() => UpdateException(UpdateErrorCode.server, '$error'),
  FileSystemException(osError: OSError(errorCode: 28)) => UpdateException(
    UpdateErrorCode.storageFull,
    '$error',
  ),
  _ => UpdateException(UpdateErrorCode.unknown, '$error'),
};
