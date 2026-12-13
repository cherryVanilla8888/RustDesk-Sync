import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/favorite_drive.dart';
import '../lib/models/favorite_transfer.dart';

void check(bool value) {
  if (!value) throw StateError('Drive check failed');
}

Future<void> main() async {
  late String challenge;
  var uploads = 0;
  var fail = false;
  final mock = MockClient((req) async {
    if (req.url.host == 'oauth2.googleapis.com') {
      final token = req.bodyFields;
      check(token['code'] == 'test-code');
      check(
        base64Url
                .encode(
                  sha256.convert(ascii.encode(token['code_verifier']!)).bytes,
                )
                .replaceAll('=', '') ==
            challenge,
      );
      return http.Response(
        '{"access_token":"fake-token","expires_in":3600}',
        200,
      );
    }
    check(req.url.host == 'www.googleapis.com');
    check(req.headers['Authorization'] == 'Bearer fake-token');
    if (fail) return http.Response('{}', 401);
    switch (req.url.path) {
      case '/drive/v3/about':
        return http.Response(
          '{"user":{"emailAddress":"test@example.org"}}',
          200,
        );
      case '/drive/v3/files':
        check(req.url.queryParameters['spaces'] == 'appDataFolder');
        return http.Response(
          req.url.queryParameters['pageToken'] == 'next'
              ? '{"files":[{"id":"two"}]}'
              : '{"files":[{"id":"one"}],"nextPageToken":"next"}',
          200,
        );
      case '/drive/v3/files/one':
        return http.Response(encodeFavorites({'123456': 'Mac'}), 200);
      case '/drive/v3/files/two':
        return http.Response(
          encodeFavorites({'123456': 'Other', '987654': 'Office'}),
          200,
        );
      case '/upload/drive/v3/files':
        uploads++;
        final data = utf8.decode(req.bodyBytes);
        check(
          req.method == 'POST' &&
              req.url.queryParameters['uploadType'] == 'multipart',
        );
        check(data.contains('"parents":["appDataFolder"]'));
        check(data.contains(encodeFavorites({'333333': 'Caffè'})));
        check(!data.contains('fake-token') && !data.contains('password'));
        return http.Response('{"id":"three"}', 200);
      default:
        throw StateError('Unexpected URL');
    }
  });
  final drive = await FavoriteDrive.login(
    mock,
    (uri) async {
      final params = uri.queryParameters;
      check(uri.host == 'accounts.google.com' && params['scope'] == driveScope);
      check(params['code_challenge_method'] == 'S256');
      challenge = params['code_challenge']!;
      final redirect = Uri.parse(params['redirect_uri']!);
      check(redirect.host == '127.0.0.1');
      for (final valid in [false, true]) {
        final res = await http.get(
          redirect.replace(
            queryParameters: {
              'state': valid ? params['state']! : 'wrong',
              'code': 'test-code',
            },
          ),
        );
        check(res.statusCode == (valid ? 200 : 400));
      }
      return true;
    },
    clientId: 'test',
    clientSecret: '',
  );
  check(drive.email == 'test@example.org');
  final remote = await drive.fetch();
  check(remote.length == 2 && remote['123456'] == 'Mac');
  await drive.upload(
    newFavorites(remote.keys, {'123456': 'Local', '333333': 'Caffè'}),
  );
  await drive.upload({});
  check(uploads == 1);
  fail = true;
  try {
    await drive.fetch();
    throw StateError('401 accepted');
  } on DriveError catch (e) {
    check(e.status == 401);
  } finally {
    drive.close();
  }
  print(
    'OK: OAuth state, PKCE, account, paging, merge, upload, expired session',
  );
}
