import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/typing_session.dart';
import '../models/admin.dart';
import '../models/app_version.dart';
import '../models/growth.dart';
import '../models/outreach.dart';
import '../models/post.dart';
import '../models/profile.dart';
import '../models/publish_outcome.dart';
import '../models/social.dart';
import '../models/video.dart';
import 'backend.dart';
import 'cognito_auth.dart';
import 'native_client.dart';

/// The Saenggak API on AWS. Every request carries the Cognito access token.
class HttpBackend implements Backend {
  HttpBackend({required String baseUrl, required this.auth, http.Client? client})
    : _base = Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/'),
      _client = client ?? platformHttpClient();

  final Uri _base;
  final CognitoAuth auth;
  final http.Client _client;

  @override
  String get myId => auth.userId;

  Future<http.Response> _send(String method, String path, {Map<String, String>? query, Object? body}) async {
    var uri = _base.resolve(path);
    if (query != null) uri = uri.replace(queryParameters: query);
    Future<http.Response> attempt() async {
      final req = http.Request(method, uri)
        ..headers['authorization'] = 'Bearer ${await auth.accessToken()}'
        ..headers['content-type'] = 'application/json';
      if (body != null) req.body = jsonEncode(body);
      return http.Response.fromStream(await _client.send(req));
    }

    var res = await attempt();
    if (res.statusCode == 401) {
      await auth.refresh();
      res = await attempt();
    }
    return res;
  }

  /// The body as JSON. A page that is not JSON, such as the firewall's or
  /// CloudFront's own error page, reads as empty so the status decides.
  Map<String, dynamic> _json(http.Response res) {
    if (res.body.isEmpty) return <String, dynamic>{};
    try {
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      return j is Map<String, dynamic> ? j : <String, dynamic>{};
    } on FormatException {
      return <String, dynamic>{};
    }
  }

  Map<String, dynamic> _ok(http.Response res) {
    final j = _json(res);
    if (res.statusCode >= 300) throw ApiException(res.statusCode, j['error'] as String? ?? 'unknown');
    return j;
  }

  @override
  Future<Profile?> me() async {
    final res = await _send('GET', 'me');
    if (res.statusCode == 404) return null;
    return Profile.fromJson(_ok(res));
  }

  @override
  Future<Profile> saveProfile({
    required String handle,
    required String displayName,
    String bio = '',
    required String locale,
    required String timeZone,
  }) async => Profile.fromJson(
    _ok(
      await _send(
        'PUT',
        'me',
        body: {'handle': handle, 'displayName': displayName, 'bio': bio, 'locale': locale, 'timeZone': timeZone},
      ),
    ),
  );

  @override
  Future<Profile> removeMyPhoto() async => Profile.fromJson(_ok(await _send('DELETE', 'me/photo')));

  @override
  Future<Profile> setPhoto(Uint8List jpeg, {bool fromAlbum = false}) async {
    final res = await _send(
      'PUT',
      'me/photo',
      body: {'jpeg': base64Encode(jpeg), 'source': fromAlbum ? 'album' : 'camera'},
    );
    final j = _json(res);
    if (res.statusCode >= 300) {
      final code = j['error'] == 'photo_refused' ? j['problem'] : j['error'];
      throw ApiException(res.statusCode, code as String? ?? 'unknown');
    }
    return Profile.fromJson(j);
  }

  @override
  Future<void> signOut() => auth.signOut();

  @override
  Future<void> deleteAccount() async {
    _ok(await _send('DELETE', 'me'));
    await auth.signOut();
  }

  @override
  Future<void> report({String? postId, String? userId, required String reason, String note = ''}) async => _ok(
    await _send(
      'POST',
      postId != null ? 'posts/$postId/report' : 'users/$userId/report',
      body: {'reason': reason, 'note': note},
    ),
  );

  @override
  Future<void> block(String userId) async => _ok(await _send('PUT', 'users/$userId/block'));

  @override
  Future<void> unblock(String userId) async => _ok(await _send('DELETE', 'users/$userId/block'));

  @override
  Future<List<BlockedUser>> blockedUsers() async => (_ok(await _send('GET', 'me/blocks'))['items'] as List)
      .cast<Map<String, dynamic>>()
      .map(BlockedUser.fromJson)
      .toList();

  @override
  Future<NotificationsPage> notifications({String? before}) async {
    // 'with=reserve' asks for the 팔로우 예약 kinds, which older apps cannot show.
    final j = _ok(await _send('GET', 'notifications', query: {'before': ?before, 'with': 'reserve'}));
    return NotificationsPage(
      (j['items'] as List).cast<Map<String, dynamic>>().map(AppNotification.fromJson).toList(),
      (j['unread'] as num? ?? 0).toInt(),
      j['next'] as String?,
    );
  }

  @override
  Future<void> markNotificationsSeen() async => _ok(await _send('POST', 'notifications/seen'));

  @override
  Future<List<OpenReport>> openReports() async => (_ok(await _send('GET', 'admin/reports'))['items'] as List)
      .cast<Map<String, dynamic>>()
      .map(OpenReport.fromJson)
      .toList();

  @override
  Future<void> resolveReport(String reportId, {String note = ''}) async =>
      _ok(await _send('POST', 'admin/reports/$reportId/resolve', body: {'note': note}));

  @override
  Future<AdminStats> adminStats() async => AdminStats.fromJson(_ok(await _send('GET', 'admin/stats')));

  @override
  Future<List<ReviewItem>> reviewQueue() async => (_ok(await _send('GET', 'admin/review'))['items'] as List)
      .cast<Map<String, dynamic>>()
      .map(ReviewItem.fromJson)
      .toList();

  @override
  Future<void> reviewPost(String postId, {required bool publish}) async =>
      _ok(await _send('POST', 'admin/posts/$postId/review', body: {'decision': publish ? 'publish' : 'keep_blocked'}));

  @override
  Future<void> removePost(String postId, {String note = ''}) async =>
      _ok(await _send('POST', 'admin/posts/$postId/remove', body: {'note': note}));

  @override
  Future<List<AdminUser>> searchUsers(String query) async =>
      (_ok(await _send('GET', 'admin/users', query: {'q': query}))['items'] as List)
          .cast<Map<String, dynamic>>()
          .map(AdminUser.fromJson)
          .toList();

  @override
  Future<void> setSuspended(String userId, {required bool suspended, String reason = '', int? days}) async => _ok(
    await _send(
      'PUT',
      'admin/users/$userId/suspension',
      body: {'suspended': suspended, 'reason': reason, 'days': ?days},
    ),
  );

  @override
  Future<AdminPostsPage> adminPosts({
    String query = '',
    String status = 'all',
    String? authorId,
    String? before,
  }) async {
    final j = _ok(
      await _send('GET', 'admin/posts', query: {'q': query, 'status': status, 'author': ?authorId, 'before': ?before}),
    );
    return AdminPostsPage([
      for (final p in j['items'] as List) AdminPost.fromJson(p as Map<String, dynamic>),
    ], j['next'] as String?);
  }

  @override
  Future<void> restorePost(String postId, {String note = ''}) async =>
      _ok(await _send('POST', 'admin/posts/$postId/restore', body: {'note': note}));

  @override
  Future<AdminUserDetail> adminUser(String userId) async =>
      AdminUserDetail.fromJson(_ok(await _send('GET', 'admin/users/$userId')));

  @override
  Future<void> addAdminNote(String userId, String body) async =>
      _ok(await _send('POST', 'admin/users/$userId/notes', body: {'body': body}));

  @override
  Future<void> removePhoto(String userId) async => _ok(await _send('DELETE', 'admin/users/$userId/photo'));

  @override
  Future<Profile> user(String id) async => Profile.fromJson(_ok(await _send('GET', 'users/$id')));

  @override
  Future<FeedPage> feed({required String lang, bool following = false, String? authorId, String? before}) async {
    final j = _ok(
      await _send(
        'GET',
        'feed',
        query: {'lang': lang, 'tab': following ? 'following' : 'all', 'author': ?authorId, 'before': ?before},
      ),
    );
    return FeedPage(_posts(j), j['next'] as String?);
  }

  @override
  Future<({bool empathized, int count})> toggleEmpathy(String postId) async {
    final j = _ok(await _send('POST', 'posts/$postId/empathy'));
    return (empathized: j['empathized'] as bool, count: (j['count'] as num).toInt());
  }

  Future<PublishOutcome> _write(
    String method,
    String path,
    String text,
    TypingSession session,
    String localDate,
  ) async {
    final http.Response res;
    try {
      res = await _send(method, path, body: {'text': text, 'session': session.toJson(), 'localDate': localDate});
    } on http.ClientException {
      return const Rejected(RejectReason.network);
    }
    if (res.statusCode == 200 || res.statusCode == 201) return Published.fromJson(_json(res));
    return Rejected.fromJson(res.statusCode, _json(res));
  }

  @override
  Future<PublishOutcome> publish({required String text, required TypingSession session, required String localDate}) =>
      _write('POST', 'posts', text, session, localDate);

  @override
  Future<PublishOutcome> edit(
    String postId, {
    required String text,
    required TypingSession session,
    required String localDate,
  }) => _write('PATCH', 'posts/$postId', text, session, localDate);

  @override
  Future<void> delete(String postId) async => _ok(await _send('DELETE', 'posts/$postId'));

  @override
  Future<Rejected?> quote(String postId, {required String text, required TypingSession session}) async {
    final http.Response res;
    try {
      res = await _send('POST', 'posts', body: {'text': text, 'session': session.toJson(), 'quoteOf': postId});
    } on http.ClientException {
      return const Rejected(RejectReason.network);
    }
    if (res.statusCode == 201 || res.statusCode == 200) return null;
    return Rejected.fromJson(res.statusCode, _json(res));
  }

  @override
  Future<FeedPage> quotes(String postId, {required String lang, String? before}) async {
    final j = _ok(await _send('GET', 'posts/$postId/quotes', query: {'lang': lang, 'cursor': ?before}));
    return FeedPage(_posts(j), j['next'] as String?);
  }

  List<Post> _posts(Map<String, dynamic> j) =>
      (j['items'] as List).cast<Map<String, dynamic>>().map((p) => Post.fromJson(p, myId: myId)).toList();

  @override
  Future<Post> post(String postId, {required String lang}) async =>
      Post.fromJson(_ok(await _send('GET', 'posts/$postId', query: {'lang': lang})), myId: myId);

  @override
  Future<void> setBookmark(String postId, bool saved) async =>
      _ok(await _send(saved ? 'PUT' : 'DELETE', 'posts/$postId/bookmark'));

  @override
  Future<List<Post>> bookmarks({required String lang}) async =>
      _posts(_ok(await _send('GET', 'bookmarks', query: {'lang': lang})));

  @override
  Future<List<PersonHit>> searchPeople(String query) async =>
      (_ok(await _send('GET', 'search/users', query: {'q': query}))['items'] as List)
          .cast<Map<String, dynamic>>()
          .map(PersonHit.fromJson)
          .toList();

  @override
  Future<List<Post>> searchPosts(String query, {required String lang}) async =>
      _posts(_ok(await _send('GET', 'search/posts', query: {'q': query, 'lang': lang})));

  @override
  Future<String> exportData() async {
    final res = await _send('GET', 'me/export');
    _ok(res);
    return const JsonEncoder.withIndent('  ').convert(jsonDecode(utf8.decode(res.bodyBytes)));
  }

  @override
  Future<String> humanCheckPhrase(String lang) async =>
      _ok(await _send('GET', 'me/human-check', query: {'lang': lang}))['phrase'] as String;

  @override
  Future<void> passHumanCheck(String text, TypingSession session) async =>
      _ok(await _send('POST', 'me/human-check', body: {'text': text, 'session': session.toJson()}));

  @override
  Future<void> follow(String userId) async => _ok(await _send('PUT', 'users/$userId/follow'));

  @override
  Future<void> unfollow(String userId) async => _ok(await _send('DELETE', 'users/$userId/follow'));

  @override
  Future<bool> reserveFollow(String userId) async =>
      _ok(await _send('PUT', 'users/$userId/reserve'))['following'] == true;

  @override
  Future<void> cancelReservation(String userId) async => _ok(await _send('DELETE', 'users/$userId/reserve'));

  @override
  Future<void> setPostAlerts(String userId, bool on) async =>
      _ok(await _send(on ? 'PUT' : 'DELETE', 'users/$userId/alerts'));

  @override
  Future<SharingSettings> sharing() async => SharingSettings.fromJson(_ok(await _send('GET', 'me/sharing')));

  @override
  Future<SharingSettings> setSharing({required bool shareOk, required bool anonymous}) async =>
      SharingSettings.fromJson(
        _ok(await _send('PUT', 'me/sharing', body: {'shareOk': shareOk, 'anonymous': anonymous})),
      );

  @override
  Future<void> registerPush(String token, String platform) async =>
      _ok(await _send('PUT', 'me/push', body: {'token': token, 'platform': platform}));

  @override
  Future<void> unregisterPush(String token) async => _ok(await _send('POST', 'me/push/remove', body: {'token': token}));

  @override
  Future<PushSettings> pushSettings() async => PushSettings.fromJson(_ok(await _send('GET', 'me/push-settings')));

  @override
  Future<PushSettings> setPushSettings(PushSettings settings) async =>
      PushSettings.fromJson(_ok(await _send('PUT', 'me/push-settings', body: settings.toJson())));

  @override
  Future<void> setPostSharing(String postId, {required bool excluded}) async =>
      _ok(await _send('PUT', 'posts/$postId/sharing', body: {'excluded': excluded}));

  @override
  Future<Invite> invite() async => Invite.fromJson(_ok(await _send('GET', 'me/invite')));

  @override
  Future<void> recordSource(String code) async => _ok(await _send('POST', 'me/source', body: {'code': code}));

  @override
  Future<DailyQuestion?> todayQuestion() async {
    final q = _ok(await _send('GET', 'questions/today'))['question'] as Map<String, dynamic>?;
    return q == null ? null : DailyQuestion(ko: q['ko'] as String, en: q['en'] as String);
  }

  @override
  Future<Dashboard> adminDashboard({int days = 30}) async =>
      Dashboard.fromJson(_ok(await _send('GET', 'admin/dashboard', query: {'days': '$days'})));

  @override
  Future<List<AuditEntry>> adminAudit({DateTime? before}) async =>
      (_ok(
                await _send(
                  'GET',
                  'admin/audit',
                  query: before == null ? null : {'before': before.toUtc().toIso8601String()},
                ),
              )['items']
              as List)
          .cast<Map<String, dynamic>>()
          .map(AuditEntry.fromJson)
          .toList();

  @override
  Future<PromoPage> promoItems(String tab) async {
    final j = _ok(await _send('GET', 'admin/promo', query: {'tab': tab}));
    return PromoPage(
      (j['items'] as List).cast<Map<String, dynamic>>().map(PromoItem.fromJson).toList(),
      (j['channels'] as List? ?? const []).cast<String>(),
    );
  }

  @override
  Future<int> runPromoPick() async => (_ok(await _send('POST', 'admin/promo/run'))['added'] as num).toInt();

  @override
  Future<void> decidePromo(
    String itemId, {
    required bool approve,
    String? caption,
    Uint8List? png,
    DateTime? at,
  }) async => _ok(
    await _send(
      'POST',
      'admin/promo/$itemId/decision',
      body: {
        'approve': approve,
        'caption': ?caption,
        if (png != null) 'png': base64Encode(png),
        if (at != null) 'scheduledFor': at.toUtc().toIso8601String(),
      },
    ),
  );

  @override
  Future<void> markPromo(String itemId, String status) async =>
      _ok(await _send('POST', 'admin/promo/$itemId/mark', body: {'status': status}));

  @override
  Future<List<LinkStat>> linkStats() async => (_ok(await _send('GET', 'admin/links'))['items'] as List)
      .cast<Map<String, dynamic>>()
      .map(LinkStat.fromJson)
      .toList();

  @override
  Future<void> createLink({required String code, required String channel, String label = ''}) async =>
      _ok(await _send('POST', 'admin/links', body: {'code': code, 'channel': channel, 'label': label}));

  @override
  Future<List<AdminQuestion>> adminQuestions() async => (_ok(await _send('GET', 'admin/questions'))['items'] as List)
      .cast<Map<String, dynamic>>()
      .map(AdminQuestion.fromJson)
      .toList();

  @override
  Future<AdminQuestion> saveQuestion(
    String day, {
    required String textKo,
    required String textEn,
    required bool approve,
  }) async => AdminQuestion.fromJson(
    _ok(await _send('PUT', 'admin/questions/$day', body: {'textKo': textKo, 'textEn': textEn, 'approve': approve})),
  );

  @override
  Future<AppVersions?> appVersions() async {
    try {
      // No token: an app signed out, or too old to sign in, still asks.
      final res = await _client.get(_base.resolve('public/app-version')).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final j = _json(res);
      return j.isEmpty ? null : AppVersions.fromJson(j);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<AppVersions> adminAppVersions() async => AppVersions.fromJson(_ok(await _send('GET', 'admin/app-version')));

  @override
  Future<AppVersions> saveAppVersions(AppVersions versions) async =>
      AppVersions.fromJson(_ok(await _send('PUT', 'admin/app-version', body: versions.toJson())));

  @override
  Future<GoalProgress> adminGoals() async => GoalProgress.fromJson(_ok(await _send('GET', 'admin/goals')));

  @override
  Future<List<Persona>> personas({String? status}) async =>
      (_ok(await _send('GET', 'admin/personas', query: status == null ? null : {'status': status}))['items'] as List)
          .cast<Map<String, dynamic>>()
          .map(Persona.fromJson)
          .toList();

  @override
  Future<int> suggestPersonas({int count = 4}) async =>
      (_ok(await _send('POST', 'admin/personas/suggest', body: {'count': count}))['added'] as num).toInt();

  @override
  Future<String> savePersona(Map<String, dynamic> form, {String? id}) async {
    if (id != null) {
      _ok(await _send('PUT', 'admin/personas/$id', body: form));
      return id;
    }
    return _ok(await _send('POST', 'admin/personas', body: form))['id'] as String;
  }

  @override
  Future<void> setPersonaStatus(String id, String status) async =>
      _ok(await _send('PUT', 'admin/personas/$id', body: {'status': status}));

  @override
  Future<PersonaPlaces> personaPlaces(String personaId) async {
    final j = _ok(await _send('GET', 'admin/personas/$personaId/places'));
    return PersonaPlaces(
      Persona.fromJson(j['persona'] as Map<String, dynamic>),
      (j['places'] as List).cast<Map<String, dynamic>>().map(OutreachPlace.fromJson).toList(),
      (j['finders'] as List? ?? const []).cast<String>(),
    );
  }

  @override
  Future<FindReport> findPlaces(String personaId) async =>
      FindReport.fromJson(_ok(await _send('POST', 'admin/personas/$personaId/find')));

  @override
  Future<OutreachSender?> outreachSender() async {
    final s = _ok(await _send('GET', 'admin/outreach-sender'))['sender'];
    return s is Map<String, dynamic> ? OutreachSender.fromJson(s) : null;
  }

  @override
  Future<OutreachSender> saveOutreachSender(OutreachSender sender) async => OutreachSender.fromJson(
    _ok(await _send('PUT', 'admin/outreach-sender', body: sender.toJson()))['sender'] as Map<String, dynamic>,
  );

  @override
  Future<SearchKeys> searchKeys() async => SearchKeys.fromJson(_ok(await _send('GET', 'admin/search-keys')));

  @override
  Future<SearchKeys> saveSearchKeys({String? youtubeApiKey, String? naverClientId, String? naverClientSecret}) async =>
      SearchKeys.fromJson(
        _ok(
          await _send(
            'PUT',
            'admin/search-keys',
            body: {
              'youtubeApiKey': ?youtubeApiKey,
              'naverClientId': ?naverClientId,
              'naverClientSecret': ?naverClientSecret,
            },
          ),
        ),
      );

  @override
  Future<void> addPlace(
    String personaId, {
    required String kind,
    required String name,
    String url = '',
    String audience = '',
    String note = '',
  }) async => _ok(
    await _send(
      'POST',
      'admin/personas/$personaId/places',
      body: {'kind': kind, 'name': name, 'url': url, 'audience': audience, 'note': note},
    ),
  );

  @override
  Future<void> updatePlace(String placeId, {String? status, String? draft}) async =>
      _ok(await _send('PUT', 'admin/places/$placeId', body: {'status': ?status, 'draft': ?draft}));

  @override
  Future<({String draft, String link})> draftOutreach(String placeId) async {
    final j = _ok(await _send('POST', 'admin/places/$placeId/draft'));
    return (draft: j['draft'] as String, link: j['link'] as String);
  }

  @override
  Future<VideoPage> promoVideos(String tab) async {
    final j = _ok(await _send('GET', 'admin/videos', query: {'tab': tab}));
    return VideoPage(
      (j['items'] as List).cast<Map<String, dynamic>>().map(PromoVideo.fromJson).toList(),
      (j['channels'] as List? ?? const []).cast<String>(),
      VideoAutoSettings.fromJson(j['settings'] as Map<String, dynamic>? ?? const {}),
    );
  }

  @override
  Future<void> decideVideo(String id, {required bool approve, String? caption, DateTime? at}) async => _ok(
    await _send(
      'POST',
      'admin/videos/$id/decision',
      body: {'approve': approve, 'caption': ?caption, 'scheduledFor': ?at?.toUtc().toIso8601String()},
    ),
  );

  @override
  Future<void> markVideo(String id, String status) async =>
      _ok(await _send('POST', 'admin/videos/$id/mark', body: {'status': status}));

  @override
  Future<VideoAutoSettings> saveVideoSettings(VideoAutoSettings settings) async {
    final j = _ok(await _send('PUT', 'admin/videos/settings', body: settings.toJson()));
    return VideoAutoSettings.fromJson(j['settings'] as Map<String, dynamic>);
  }

  @override
  Future<List<String>> publishVideoNow(String id, {String? caption}) async {
    final j = _ok(await _send('POST', 'admin/videos/$id/publish', body: {'caption': ?caption}));
    return (j['channels'] as List).cast<String>();
  }

  @override
  Future<({String status, String? failReason})> tiktokVideoStatus(String id) async {
    final j = _ok(await _send('GET', 'admin/videos/$id/tiktok'));
    return (status: j['status'] as String, failReason: j['failReason'] as String?);
  }

  @override
  Future<List<VideoAccount>> videoAccounts() async {
    final j = _ok(await _send('GET', 'admin/videos/accounts'));
    return (j['accounts'] as List).cast<Map<String, dynamic>>().map(VideoAccount.fromJson).toList();
  }

  VideoAccount _account(Map<String, dynamic> j) => VideoAccount.fromJson(j['account'] as Map<String, dynamic>);

  @override
  Future<VideoAccount> saveVideoApp(String channel, {required String clientId, required String clientSecret}) async =>
      _account(
        _ok(
          await _send(
            'PUT',
            'admin/videos/accounts/$channel/app',
            body: {'clientId': clientId, 'clientSecret': clientSecret},
          ),
        ),
      );

  @override
  Future<Uri> startVideoConnect(String channel) async =>
      Uri.parse(_ok(await _send('POST', 'admin/videos/accounts/$channel/start'))['url'] as String);

  @override
  Future<VideoAccount> finishVideoConnect(String channel, {required String code, required String state}) async =>
      _account(_ok(await _send('POST', 'admin/videos/accounts/$channel/finish', body: {'code': code, 'state': state})));

  @override
  Future<VideoAccount> disconnectVideoAccount(String channel) async =>
      _account(_ok(await _send('DELETE', 'admin/videos/accounts/$channel')));

  @override
  Future<VideoAccount> saveInstagramToken(String token) async =>
      _account(_ok(await _send('PUT', 'admin/videos/accounts/instagram/token', body: {'token': token})));
}
