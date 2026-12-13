import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'favorite_transfer.dart';

const driveScope = 'https://www.googleapis.com/auth/drive.appdata';
const driveClientId = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
const _secret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');
const _filename = 'rustdesk-favorites-v1.json';
const _timeout = Duration(seconds: 30);

String _base64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
String _random() {
  final rng = Random.secure();
  return _base64(List.generate(32, (_) => rng.nextInt(256)));
}

class DriveError implements Exception {
  final int status;
  DriveError(this.status);
}

class FavoriteDrive {
  final http.Client client;
  final String _token;
  final DateTime _expires;
  final String email;
  FavoriteDrive._(this.client, this._token, this._expires, this.email);

  bool get expired => !DateTime.now().isBefore(_expires);
  void close() => client.close();

  static Future<FavoriteDrive> login(
    http.Client client,
    Future<bool> Function(Uri) launch, {
    String clientId = driveClientId,
    String clientSecret = _secret,
  }) async {
    if (clientId.isEmpty) throw StateError('Missing desktop OAuth client');
    final verifier = _random();
    final state = _random();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}/';
    final result = Completer<String>();
    server.listen((request) async {
      final query = request.uri.queryParameters;
      final valid =
          request.method == 'GET' &&
          request.uri.path == '/' &&
          query['state'] == state &&
          !result.isCompleted;
      final code = query['code'];
      request.response.headers.set('Cache-Control', 'no-store');
      request.response.headers.set('Referrer-Policy', 'no-referrer');
      request.response.statusCode = valid ? 200 : 400;
      request.response.write(valid ? 'Return to RustDesk.' : 'Invalid request');
      try {
        await request.response.close();
      } finally {
        if (valid && !result.isCompleted) result.complete(code ?? '');
      }
    });
    late final String code;
    try {
      final uri = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': clientId,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': driveScope,
        'state': state,
        'prompt': 'select_account',
        'access_type': 'online',
        'code_challenge_method': 'S256',
        'code_challenge': _base64(sha256.convert(ascii.encode(verifier)).bytes),
      });
      if (!await launch(uri)) throw StateError('Browser unavailable');
      code = await result.future.timeout(const Duration(minutes: 3));
      if (code.isEmpty) throw DriveError(403);
    } finally {
      await server.close(force: true);
    }
    final response = await client
        .post(
          Uri.https('oauth2.googleapis.com', '/token'),
          body: {
            'code': code,
            'client_id': clientId,
            'redirect_uri': redirect,
            if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
            'code_verifier': verifier,
            'grant_type': 'authorization_code',
          },
        )
        .timeout(_timeout);
    if (response.statusCode != 200) throw DriveError(response.statusCode);
    final auth = jsonDecode(utf8.decode(response.bodyBytes));
    final String token = auth['access_token'];
    final expires = DateTime.now().add(
      Duration(seconds: (auth['expires_in'] as int) - 60),
    );
    final session = FavoriteDrive._(client, token, expires, '');
    final user = jsonDecode(
      await session._request('/drive/v3/about', {
        'fields': 'user(emailAddress)',
      }),
    );
    final String email = user['user']['emailAddress'];
    if (email.isEmpty) throw const FormatException();
    return FavoriteDrive._(client, token, expires, email);
  }

  Future<String> _request(
    String path,
    Map<String, String> params, {
    String? body,
    String? contentType,
  }) async {
    if (expired) throw DriveError(401);
    final req =
        http.Request(
            body == null ? 'GET' : 'POST',
            Uri.https('www.googleapis.com', path, params),
          )
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer $_token';
    if (body != null) {
      req.headers['Content-Type'] = contentType!;
      req.bodyBytes = utf8.encode(body);
    }
    final res = await client.send(req).timeout(_timeout);
    final bytes = <int>[];
    await for (final chunk in res.stream.timeout(_timeout)) {
      if (bytes.length + chunk.length > maxBytes) throw const FormatException();
      bytes.addAll(chunk);
    }
    if (res.statusCode ~/ 100 != 2) throw DriveError(res.statusCode);
    return utf8.decode(bytes);
  }

  // Immutable batches avoid overwriting additions from another device.
  Future<Map<String, String>> fetch() async {
    final names = <String, String>{};
    String? page;
    final seen = <String>{};
    do {
      final doc = jsonDecode(
        await _request('/drive/v3/files', {
          'spaces': 'appDataFolder',
          'q': "name = '$_filename' and trashed = false",
          'fields': 'nextPageToken,files(id)',
          'orderBy': 'createdTime',
          if (page != null) 'pageToken': page,
        }),
      );
      for (final file in doc['files']) {
        final String id = file['id'];
        if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id))
          throw const FormatException();
        final batch = decodeFavorites(
          await _request('/drive/v3/files/$id', {'alt': 'media'}),
        );
        batch.forEach((key, value) => names.putIfAbsent(key, () => value));
      }
      page = doc['nextPageToken'];
      if (page != null && !seen.add(page)) throw const FormatException();
    } while (page != null);
    return names;
  }

  Future<void> upload(Map<String, String> additions) async {
    if (additions.isEmpty) return;
    final boundary = _random();
    final metadata = jsonEncode({
      'name': _filename,
      'parents': ['appDataFolder'],
      'mimeType': 'application/json',
    });
    final body = [
      for (final part in [metadata, encodeFavorites(additions)])
        '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$part\r\n',
      '--$boundary--\r\n',
    ].join();
    await _request(
      '/upload/drive/v3/files',
      {'uploadType': 'multipart', 'fields': 'id'},
      body: body,
      contentType: 'multipart/related; boundary=$boundary',
    );
  }
}
