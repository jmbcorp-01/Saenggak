import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saenggak/api/backend.dart';
import 'package:saenggak/api/cognito_auth.dart';
import 'package:saenggak/api/config.dart';
import 'package:saenggak/api/http_backend.dart';
import 'package:saenggak/api/token_store.dart';
import 'package:saenggak/core/typing_session.dart';
import 'package:saenggak/models/publish_outcome.dart';

const config = ApiConfig(apiUrl: 'https://api.example.com', region: 'us-east-1', clientId: 'client');

/// A JWT with the given subject. Signature is not checked by the app.
String token(String sub) {
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub})}.sig';
}

/// Answers Cognito sign-in with fresh tokens each time, and counts refreshes.
class FakeCognito {
  int refreshes = 0;
  http.Response handle(http.Request req) {
    final target = req.headers['x-amz-target']!;
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    if (target.endsWith('InitiateAuth')) {
      if (body['AuthFlow'] == 'REFRESH_TOKEN_AUTH') refreshes++;
      if (body['AuthParameters']['PASSWORD'] == 'wrong') {
        return http.Response(jsonEncode({'__type': 'NotAuthorizedException', 'message': 'x'}), 400);
      }
      return http.Response(
        jsonEncode({
          'AuthenticationResult': {'AccessToken': token('user-1'), 'RefreshToken': 'r', 'ExpiresIn': 3600},
        }),
        200,
      );
    }
    return http.Response('{}', 200);
  }
}

void main() {
  late FakeCognito cognito;
  late List<http.Request> apiCalls;
  late http.Response Function(http.Request) api;
  late HttpBackend backend;

  setUp(() async {
    cognito = FakeCognito();
    apiCalls = [];
    final client = MockClient((req) async {
      if (req.url.host.startsWith('cognito-idp')) return cognito.handle(req);
      apiCalls.add(req);
      return api(req);
    });
    final auth = CognitoAuth(config, client: client);
    await auth.signIn('a@b.c', 'secret-password');
    backend = HttpBackend(baseUrl: config.apiUrl, auth: auth, client: client);
  });

  test('asks for app versions without a token, and carries on when the server cannot say', () async {
    api = (req) => http.Response(
      jsonEncode({
        'ios': {'latest': '1.0.4', 'required': '1.0.0', 'url': 'https://apps.apple.com/app/id1'},
        'android': {'latest': '', 'required': '', 'url': null},
      }),
      200,
    );
    final v = await backend.appVersions();
    expect(apiCalls.single.url.toString(), 'https://api.example.com/public/app-version');
    expect(apiCalls.single.headers['authorization'], isNull);
    expect(v!.ios.latest, '1.0.4');
    expect(v.android.url, isNull);
    api = (req) => http.Response('<html>', 502);
    expect(await backend.appVersions(), isNull);
  });

  test('signs in and reads the user id from the token', () {
    expect(backend.myId, 'user-1');
  });

  test('keeps the refresh token so the next launch is still signed in, until sign-out', () async {
    final store = MemoryTokenStore();
    final client = MockClient((req) async => cognito.handle(req));
    final first = CognitoAuth(config, client: client, store: store);
    await first.signIn('a@b.c', 'secret-password');
    expect(store.token, 'r');

    final next = CognitoAuth(config, client: client, store: store);
    expect(await next.restore(), isTrue);
    expect(next.userId, 'user-1');

    await next.signOut();
    expect(store.token, isNull);
    expect(store.access, isNull);
    expect(next.signedIn, isFalse);
    expect(await CognitoAuth(config, client: client, store: store).restore(), isFalse);
  });

  test('a launch within the access token\'s hour asks Cognito nothing', () async {
    final store = MemoryTokenStore();
    final client = MockClient((req) async => cognito.handle(req));
    var now = DateTime(2026, 11, 27, 9);
    await CognitoAuth(config, client: client, store: store, clock: () => now).signIn('a@b.c', 'secret-password');
    final before = cognito.refreshes;

    now = now.add(const Duration(minutes: 30));
    final next = CognitoAuth(config, client: client, store: store, clock: () => now);
    expect(await next.restore(), isTrue);
    expect(next.userId, 'user-1');
    expect(cognito.refreshes, before);

    // Too close to expiry: refreshed as before.
    now = now.add(const Duration(minutes: 27));
    expect(await CognitoAuth(config, client: client, store: store, clock: () => now).restore(), isTrue);
    expect(cognito.refreshes, before + 1);
  });

  test('a saved access token that cannot be read falls back to a refresh', () async {
    final store = MemoryTokenStore()
      ..token = 'r'
      ..access = 'not json';
    final client = MockClient((req) async => cognito.handle(req));
    expect(await CognitoAuth(config, client: client, store: store).restore(), isTrue);
    expect(cognito.refreshes, 1);
  });

  test('a refresh token Cognito no longer accepts is forgotten', () async {
    final store = MemoryTokenStore()..token = 'revoked';
    final client = MockClient(
      (req) async => http.Response(jsonEncode({'__type': 'NotAuthorizedException', 'message': 'x'}), 400),
    );
    expect(await CognitoAuth(config, client: client, store: store).restore(), isFalse);
    expect(store.token, isNull);
  });

  test('resets a password with the emailed code', () async {
    final calls = <String>[];
    final client = MockClient((req) async {
      calls.add('${req.headers['x-amz-target']!.split('.').last} ${req.body}');
      return http.Response('{}', 200);
    });
    final auth = CognitoAuth(config, client: client);
    await auth.forgotPassword('a@b.c');
    await auth.resetPassword('a@b.c', '123456', 'NewPassword1');
    expect(calls[0], startsWith('ForgotPassword'));
    expect(calls[1], contains('"ConfirmationCode":"123456"'));
  });

  test('maps Cognito errors to messages', () async {
    final auth = CognitoAuth(config, client: MockClient((req) async => cognito.handle(req)));
    await expectLater(
      auth.signIn('a@b.c', 'wrong'),
      throwsA(isA<AuthException>().having((e) => e.message, 'message', '이메일이나 비밀번호가 맞지 않아요.')),
    );
  });

  test('a firewall page that is not JSON becomes an ApiException with its status', () async {
    api = (_) => http.Response('<html>Request blocked</html>', 403);
    await expectLater(backend.toggleEmpathy('p1'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)));
    final session = TypingSession()..record(inserted: 1, deleted: 0);
    final out = await backend.publish(text: '글', session: session, localDate: '2026-11-25');
    expect(out, isA<Rejected>());
  });

  test('a post held for a typing check is reported as such, and other calls throw 428', () async {
    api = (_) => http.Response(jsonEncode({'error': 'human_check'}), 428);
    final session = TypingSession()..record(inserted: 1, deleted: 0);
    final out = await backend.publish(text: '글', session: session, localDate: '2026-11-25');
    expect((out as Rejected).reason, RejectReason.humanCheck);
    await expectLater(backend.toggleEmpathy('p1'), throwsA(predicate(isHumanCheck)));
  });

  test('search, bookmarks and the typing check use their routes', () async {
    api = (req) => http.Response.bytes(
      utf8.encode(
        jsonEncode(
          req.url.path.endsWith('human-check') && req.method == 'GET'
              ? {'phrase': '창밖으로 바람 소리가 들린다'}
              : {
                  'items': req.url.path.endsWith('users')
                      ? [
                          {'id': 'u1', 'handle': 'mina', 'displayName': '미나', 'bio': '', 'photoUrl': null},
                        ]
                      : [],
                },
        ),
      ),
      200,
    );
    expect((await backend.searchPeople('미나')).single.handle, 'mina');
    expect(await backend.searchPosts('비 오는 날', lang: 'ko'), isEmpty);
    await backend.setBookmark('p1', true);
    await backend.setBookmark('p1', false);
    expect(await backend.humanCheckPhrase('ko'), '창밖으로 바람 소리가 들린다');
    expect(apiCalls.map((r) => '${r.method} ${r.url.path}'), [
      'GET /search/users',
      'GET /search/posts',
      'PUT /posts/p1/bookmark',
      'DELETE /posts/p1/bookmark',
      'GET /me/human-check',
    ]);
  });

  test('publishes with the session and parses the extras', () async {
    api = (_) => http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'id': 'p1',
          'typingMs': 61000,
          'similar': {'people': 12, 'show': true},
          'firstPhrases': ['기대고 싶었던 날'],
          'writingDays': 4,
          'followUnlocked': false,
        }),
      ),
      201,
    );
    final session = TypingSession()..record(inserted: 1, deleted: 0);
    final out = await backend.publish(text: '글', session: session, localDate: '2026-11-25');

    final req = apiCalls.single;
    expect(req.method, 'POST');
    expect(req.url.toString(), 'https://api.example.com/posts');
    expect(req.headers['authorization'], startsWith('Bearer '));
    final sent = jsonDecode(req.body) as Map<String, dynamic>;
    expect(sent['localDate'], '2026-11-25');
    expect((sent['session'] as Map)['events'], hasLength(1));

    expect(out, isA<Published>());
    final p = out as Published;
    expect(p.similarPeople, 12);
    expect(p.firstPhrases, ['기대고 싶었던 날']);
    expect(p.typingTime, const Duration(seconds: 61));
  });

  test('uploads the photo as base64 and reads the new photo URL', () async {
    api = (_) => http.Response(
      jsonEncode({'id': 'user-1', 'handle': 'me', 'displayName': 'Me', 'photoUrl': 'https://cdn.example/photos/a.jpg'}),
      200,
    );
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2]);
    final me = await backend.setPhoto(jpeg);

    final req = apiCalls.single;
    expect(req.method, 'PUT');
    expect(req.url.toString(), 'https://api.example.com/me/photo');
    expect((jsonDecode(req.body) as Map)['jpeg'], base64Encode(jpeg));
    expect((jsonDecode(req.body) as Map)['source'], 'camera');
    expect(me.photoUrl, 'https://cdn.example/photos/a.jpg');

    await backend.setPhoto(jpeg, fromAlbum: true);
    expect((jsonDecode(apiCalls.last.body) as Map)['source'], 'album');
  });

  test('a refused photo throws with the reason', () async {
    api = (_) => http.Response(jsonEncode({'error': 'photo_refused', 'problem': 'many_faces'}), 422);
    await expectLater(
      backend.setPhoto(Uint8List.fromList([0xFF, 0xD8, 0xFF])),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'many_faces')),
    );
  });

  test('turns a blocked post into a message', () async {
    api = (_) => http.Response(jsonEncode({'error': 'blocked', 'reason': 'profanity'}), 422);
    final out = await backend.publish(text: '글', session: TypingSession(), localDate: '2026-11-25');
    expect((out as Rejected).message, '욕설이나 비하 표현이 있어 올리지 않았어요.');
  });

  test('explains the hourly limit and a filter outage', () async {
    for (final (status, code, reason) in [
      (429, 'rate_limited', RejectReason.rateLimited),
      (503, 'filter_unavailable', RejectReason.filterUnavailable),
      (409, 'profile_required', RejectReason.profileRequired),
    ]) {
      api = (_) => http.Response(jsonEncode({'error': code}), status);
      final out = await backend.publish(text: '글', session: TypingSession(), localDate: '2026-11-25');
      expect((out as Rejected).reason, reason);
    }
  });

  test('edit uses PATCH and reports a locked post', () async {
    api = (_) => http.Response(jsonEncode({'error': 'locked'}), 409);
    final out = await backend.edit('p1', text: '글', session: TypingSession(), localDate: '2026-11-25');
    expect(apiCalls.single.method, 'PATCH');
    expect(apiCalls.single.url.path, '/posts/p1');
    expect((out as Rejected).reason, RejectReason.locked);
  });

  test('reads the feed with translations and Postgres timestamps', () async {
    api = (_) => http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'items': [
            {
              'id': 'p1',
              'authorId': 'user-2',
              'authorHandle': 'dan',
              'authorName': 'Dan',
              'photoKey': null,
              'body': 'Hello there',
              'lang': 'en',
              'typingMs': 5000,
              'empathyCount': 0,
              'empathizedByMe': false,
              'createdAt': '2026-11-25 01:02:03.456+00',
              'editedAt': null,
              'translation': {'lang': 'ko', 'body': '안녕하세요'},
            },
          ],
          'next': null,
        }),
      ),
      200,
    );
    final page = await backend.feed(lang: 'ko', following: true, before: '2026-11-25T00:00:00Z');
    expect(apiCalls.single.url.queryParameters, {'lang': 'ko', 'tab': 'following', 'before': '2026-11-25T00:00:00Z'});
    final post = page.items.single;
    expect(post.translation, '안녕하세요');
    expect(post.createdAt, DateTime.utc(2026, 11, 25, 1, 2, 3, 456));
    expect(post.isMine, isFalse);
  });

  test('refreshes the token once on 401', () async {
    var first = true;
    api = (_) {
      if (first) {
        first = false;
        return http.Response('{"message":"Unauthorized"}', 401);
      }
      return http.Response(jsonEncode({'empathized': true, 'count': 3}), 200);
    };
    final r = await backend.toggleEmpathy('p1');
    expect(r.count, 3);
    expect(cognito.refreshes, 1);
    expect(apiCalls, hasLength(2));
  });

  test('a new account has no profile yet', () async {
    api = (_) => http.Response(jsonEncode({'error': 'not_found'}), 404);
    expect(await backend.me(), isNull);
  });
}
