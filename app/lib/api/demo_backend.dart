import 'dart:convert';
import 'dart:typed_data';

import '../core/quote_rules.dart';
import '../core/weighted_length.dart';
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
import '../models/writer_level.dart';
import 'backend.dart';

/// Sample data kept in memory. Used when no server is configured and in tests.
/// The server's content filter and embeddings are not run here: the similar
/// count is a fixed sample and first phrases use a simple word window.
class DemoBackend implements Backend {
  DemoBackend({DateTime Function()? clock, List<Post>? posts, Profile? me})
    : _clock = clock ?? DateTime.now,
      _me = me ?? _sampleMe {
    _posts.addAll(posts ?? _samplePosts(_clock()));
  }

  final DateTime Function() _clock;
  Profile _me;
  final List<Post> _posts = [];
  final Set<String> _claimed = {};
  final Set<String> _days = {};
  final Set<String> _following = {};
  final Set<String> _reserved = {};

  /// Writing days of other writers, for tests; the sample writers otherwise.
  final Map<String, int> writerDays = {};
  int _next = 0;

  static const _sampleMe = Profile(
    id: 'me',
    handle: 'yoonseo',
    displayName: '윤서',
    bio: '조용한 날에 생각을 씁니다.',
    writingDays: 7,
    postCount: 9,
    level: 1,
    isMe: true,
    isAdmin: true,
  );

  @override
  String get myId => _me.id;

  @override
  Future<Profile?> me() async => _me;

  @override
  Future<Profile> saveProfile({
    required String handle,
    required String displayName,
    String bio = '',
    required String locale,
    required String timeZone,
  }) async {
    _me = Profile(
      id: _me.id,
      handle: handle,
      displayName: displayName,
      bio: bio,
      locale: locale,
      timeZone: timeZone,
      writingDays: _me.writingDays,
      postCount: _me.postCount,
      level: _me.level,
      lastPostAt: _me.lastPostAt,
      followUnlocked: _me.followUnlocked,
      isMe: true,
      isAdmin: _me.isAdmin,
      photoUrl: _me.photoUrl,
    );
    return _me;
  }

  /// No face check here; the photo is kept as a data URL.
  @override
  Future<Profile> setPhoto(Uint8List jpeg, {bool fromAlbum = false}) async {
    if (jpeg.length < 3 || jpeg[0] != 0xFF || jpeg[1] != 0xD8 || jpeg[2] != 0xFF) {
      throw const ApiException(400, 'bad_image');
    }
    return _me = _mine(photoUrl: 'data:image/jpeg;base64,${base64Encode(jpeg)}');
  }

  @override
  Future<Profile> removeMyPhoto() async => _me = _mine(photoUrl: null);

  Profile _mine({required String? photoUrl}) => Profile(
      id: _me.id,
      handle: _me.handle,
      displayName: _me.displayName,
      bio: _me.bio,
      locale: _me.locale,
      timeZone: _me.timeZone,
      writingDays: _me.writingDays,
      postCount: _me.postCount,
      level: _me.level,
      lastPostAt: _me.lastPostAt,
      followUnlocked: _me.followUnlocked,
      isMe: true,
      isAdmin: _me.isAdmin,
      photoUrl: photoUrl,
    );

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount() async {
    _posts.removeWhere((p) => p.authorId == _me.id);
  }

  // The demo's sample person is an admin, so the admin pages can be tried offline.
  final Set<String> _suspended = {};
  final List<ReviewItem> _queue = [];

  final List<OpenReport> _reports = [];
  final Map<String, BlockedUser> _blocked = {};
  final List<AppNotification> notificationItems = [];
  int _seen = 0;

  @override
  Future<void> report({String? postId, String? userId, required String reason, String note = ''}) async {
    _guard();
    final p = postId == null ? null : _posts.firstWhere((p) => p.id == postId);
    final id = p?.authorId ?? userId!;
    final author = _posts.firstWhere((x) => x.authorId == id, orElse: () => p!);
    _reports.add(
      OpenReport(
        id: '${_reports.length + 1}',
        reason: reason,
        note: note,
        userId: id,
        userHandle: author.authorHandle,
        userName: author.authorName,
        reporterHandle: _me.handle,
        postId: postId,
        postBody: p?.body,
        createdAt: _clock(),
      ),
    );
  }

  @override
  Future<void> block(String userId) async {
    _guard();
    final p = _posts.firstWhere((x) => x.authorId == userId);
    _blocked[userId] = BlockedUser(id: userId, handle: p.authorHandle, displayName: p.authorName);
    _following.remove(userId);
  }

  @override
  Future<void> unblock(String userId) async => _blocked.remove(userId);

  @override
  Future<List<BlockedUser>> blockedUsers() async => _blocked.values.toList();

  @override
  Future<NotificationsPage> notifications({String? before}) async =>
      NotificationsPage(List.of(notificationItems), notificationItems.length - _seen, null);

  @override
  Future<void> markNotificationsSeen() async => _seen = notificationItems.length;

  @override
  Future<List<OpenReport>> openReports() async => List.of(_reports);

  @override
  Future<void> resolveReport(String reportId, {String note = ''}) async =>
      _reports.removeWhere((r) => r.id == reportId);

  @override
  Future<AdminStats> adminStats() async => AdminStats(
    users: {..._posts.map((p) => p.authorId), _me.id}.length,
    usersToday: 1,
    posts: _posts.length,
    postsToday: _posts.where((p) => _clock().difference(p.createdAt).inDays < 1).length,
    pendingReview: _queue.length,
    suspended: _suspended.length,
    openReports: _reports.length,
  );

  @override
  Future<List<ReviewItem>> reviewQueue() async => List.of(_queue);

  /// Adds a held post to the demo's review queue.
  void hold(ReviewItem item) => _queue.add(item);

  @override
  Future<void> reviewPost(String postId, {required bool publish}) async => _queue.removeWhere((q) => q.id == postId);

  @override
  Future<void> removePost(String postId, {String note = ''}) async {
    final i = _posts.indexWhere((p) => p.id == postId);
    if (i < 0) return;
    _removed.add(_posts.removeAt(i));
    _adminLog.add(AdminLogLine(text: 'remove_post', note: note, adminHandle: _me.handle, at: _clock()));
  }

  /// Posts an admin took down, which can be put back.
  final _removed = <Post>[];
  final _adminLog = <AdminLogLine>[];
  final _notes = <String, List<AdminLogLine>>{};
  final _until = <String, DateTime>{};

  AdminPost _adminPost(Post p, String status) => AdminPost(
    id: p.id,
    authorId: p.authorId,
    authorHandle: p.authorHandle,
    authorName: p.authorName,
    body: p.body,
    status: status,
    removedByAdmin: status == 'deleted',
    empathies: p.empathyCount,
    createdAt: p.createdAt,
  );

  @override
  Future<AdminPostsPage> adminPosts({
    String query = '',
    String status = 'all',
    String? authorId,
    String? before,
  }) async {
    final q = query.toLowerCase();
    final all = [
      if (status == 'all' || status == 'published')
        for (final p in _posts) _adminPost(p, 'published'),
      if (status == 'all' || status == 'deleted')
        for (final p in _removed) _adminPost(p, 'deleted'),
    ];
    return AdminPostsPage([
      for (final p in all)
        if ((authorId == null || p.authorId == authorId) &&
            (q.isEmpty || p.body.toLowerCase().contains(q) || p.authorHandle.contains(q)))
          p,
    ], null);
  }

  @override
  Future<void> restorePost(String postId, {String note = ''}) async {
    final i = _removed.indexWhere((p) => p.id == postId);
    if (i < 0) throw const ApiException(404, 'not_found');
    _posts.insert(0, _removed.removeAt(i));
    _adminLog.add(AdminLogLine(text: 'restore_post', note: note, adminHandle: _me.handle, at: _clock()));
  }

  @override
  Future<AdminUserDetail> adminUser(String userId) async {
    final user = (await searchUsers(''))
        .firstWhere((u) => u.id == userId, orElse: () => throw const ApiException(404, 'not_found'));
    return AdminUserDetail(
      user: AdminUser(
        id: user.id,
        handle: user.handle,
        displayName: user.displayName,
        posts: user.posts,
        suspended: user.suspended,
        suspendedUntil: _until[userId],
        createdAt: DateTime(2026, 11, 1),
      ),
      source: 'invite · SAENG2K7',
      posts: (await adminPosts(authorId: userId)).items,
      history: _adminLog.reversed.toList(),
      notes: _notes[userId] ?? const [],
    );
  }

  @override
  Future<void> addAdminNote(String userId, String body) async =>
      (_notes[userId] ??= []).insert(0, AdminLogLine(text: body, adminHandle: _me.handle, at: _clock()));

  @override
  Future<List<AdminUser>> searchUsers(String query) async {
    final q = query.toLowerCase();
    final seen = <String>{};
    return [
      for (final p in _posts)
        if (seen.add(p.authorId) && (q.isEmpty || p.authorHandle.contains(q) || p.authorName.toLowerCase().contains(q)))
          AdminUser(
            id: p.authorId,
            handle: p.authorHandle,
            displayName: p.authorName,
            posts: _posts.where((x) => x.authorId == p.authorId).length,
            suspended: _suspended.contains(p.authorId),
            suspendedUntil: _until[p.authorId],
            createdAt: DateTime(2026, 11, 1),
          ),
    ];
  }

  @override
  Future<void> setSuspended(String userId, {required bool suspended, String reason = '', int? days}) async {
    suspended ? _suspended.add(userId) : _suspended.remove(userId);
    if (suspended && days != null) {
      _until[userId] = _clock().add(Duration(days: days));
    } else {
      _until.remove(userId);
    }
    _adminLog.add(
      AdminLogLine(text: suspended ? 'suspend' : 'unsuspend', note: reason, adminHandle: _me.handle, at: _clock()),
    );
  }

  @override
  Future<void> removePhoto(String userId) async {}

  @override
  Future<Profile> user(String id) async {
    if (id == _me.id) return _me;
    final p = _posts.firstWhere((p) => p.authorId == id, orElse: () => throw const ApiException(404, 'not_found'));
    return Profile(
      id: id,
      handle: p.authorHandle,
      displayName: p.authorName,
      writingDays: _daysOf(id),
      postCount: _demoWriters[id]?.$2 ?? 30,
      level: p.authorLevel,
      lastPostAt: p.authorLastPostAt,
      followUnlocked: _daysOf(id) >= 10,
      followers: _following.contains(id) ? 1 : 0,
      followedByMe: _following.contains(id),
      reservedByMe: _reserved.contains(id),
      alertsOn: _alerts.contains(id),
      blockedByMe: _blocked.containsKey(id),
    );
  }

  @override
  Future<FeedPage> feed({required String lang, bool following = false, String? authorId, String? before}) async {
    final items = _posts
        .where((p) => authorId == null || p.authorId == authorId)
        .where((p) => !following || _following.contains(p.authorId))
        .where((p) => !_blocked.containsKey(p.authorId))
        .toList();
    return FeedPage(items, null);
  }

  @override
  Future<({bool empathized, int count})> toggleEmpathy(String postId) async {
    _guard();
    final i = _posts.indexWhere((p) => p.id == postId);
    if (i < 0 || _posts[i].isMine) throw const ApiException(404, 'not_found');
    final p = _posts[i];
    _posts[i] = p.copyWith(
      empathizedByMe: !p.empathizedByMe,
      empathyCount: p.empathyCount + (p.empathizedByMe ? -1 : 1),
    );
    return (empathized: _posts[i].empathizedByMe, count: _posts[i].empathyCount);
  }

  @override
  Future<PublishOutcome> publish({
    required String text,
    required TypingSession session,
    required String localDate,
  }) async {
    if (wantsHumanCheck) return const Rejected(RejectReason.humanCheck);
    final post = Post(
      id: 'local-${_next++}',
      authorId: _me.id,
      authorName: _me.displayName,
      authorHandle: _me.handle,
      body: WeightedLength.tidy(text),
      lang: RegExp('[가-힣]').hasMatch(text) ? 'ko' : 'en',
      createdAt: _clock(),
      typingTime: session.activeDuration,
      empathyCount: 0,
      isMine: true,
    );
    _posts.insert(0, post);
    return _published(post, localDate, isNew: true);
  }

  @override
  Future<PublishOutcome> edit(
    String postId, {
    required String text,
    required TypingSession session,
    required String localDate,
  }) async {
    final i = _posts.indexWhere((p) => p.id == postId && p.isMine);
    if (i < 0) return const Rejected(RejectReason.notFound);
    final old = _posts[i];
    if (old.empathyCount > 0) return const Rejected(RejectReason.locked);
    _posts[i] = Post(
      id: old.id,
      authorId: old.authorId,
      authorName: old.authorName,
      authorHandle: old.authorHandle,
      body: WeightedLength.tidy(text),
      lang: old.lang,
      createdAt: old.createdAt,
      editedAt: _clock(),
      typingTime: old.typingTime + session.activeDuration,
      empathyCount: 0,
      isMine: true,
    );
    return _published(_posts[i], localDate);
  }

  Published _published(Post post, String localDate, {bool isNew = false}) {
    if (_days.add(localDate)) {
      _me = _me.copyWith(writingDays: _me.writingDays + 1, followUnlocked: _me.writingDays + 1 >= _me.daysToFollow);
      if (_me.followUnlocked) {
        // 팔로우 예약 go through once both sides have 10 days.
        final due = _reserved.where((id) => _daysOf(id) >= 10).toList();
        _reserved.removeAll(due);
        _following.addAll(due);
      }
    }
    final before = writerLevel(_me.writingDays, _me.postCount);
    if (isNew) {
      final posts = _me.postCount + 1;
      _me = _me.copyWith(postCount: posts, level: writerLevel(_me.writingDays, posts), lastPostAt: _clock());
    }
    final firsts = <String>[];
    for (final phrase in demoPhrases(post.body)) {
      if (firsts.length == 3) break;
      if (_claimed.add(phrase.toLowerCase())) firsts.add(phrase);
    }
    return Published(
      postId: post.id,
      typingTime: post.typingTime,
      similarPeople: 4,
      showSimilar: true,
      firstPhrases: firsts,
      writingDays: _me.writingDays,
      followUnlocked: _me.followUnlocked,
      postCount: _me.postCount,
      level: _me.level,
      levelUp: isNew && (_me.level ?? 1) > before,
    );
  }

  @override
  Future<void> delete(String postId) async => _posts.removeWhere((p) => p.id == postId && p.isMine);

  @override
  Future<Rejected?> quote(String postId, {required String text, required TypingSession session}) async {
    if (wantsHumanCheck) return const Rejected(RejectReason.humanCheck);
    final i = _posts.indexWhere((p) => p.id == postId);
    if (i < 0) return const Rejected(RejectReason.notFound);
    final target = _posts[i];
    if (target.isQuote || target.isMine) return const Rejected(RejectReason.notQuotable);
    if (target.quotedByMe) return const Rejected(RejectReason.alreadyQuoted);
    final line = QuoteRules.tidy(text);
    switch (QuoteRules.check(line, target.body)) {
      case QuoteVerdict.tooShort:
        return const Rejected(RejectReason.quoteTooShort);
      case QuoteVerdict.tooLong:
        return const Rejected(RejectReason.quoteTooLong);
      case QuoteVerdict.copied:
        return const Rejected(RejectReason.quoteCopied);
      case QuoteVerdict.ok:
    }
    _posts[i] = target.copyWith(
      quotedByMe: true,
      quotedBy: [
        Quoter(id: _me.id, handle: _me.handle, name: _me.displayName, photoUrl: _me.photoUrl),
        ...target.quotedBy.take(2),
      ],
    );
    _posts.insert(
      0,
      Post(
        id: 'local-${_next++}',
        authorId: _me.id,
        authorName: _me.displayName,
        authorHandle: _me.handle,
        authorPhotoUrl: _me.photoUrl,
        body: line,
        lang: RegExp('[가-힣]').hasMatch(line) ? 'ko' : 'en',
        createdAt: _clock(),
        typingTime: session.activeDuration,
        empathyCount: 0,
        isMine: true,
        isQuote: true,
        quoteOf: QuotedPost.of(target),
      ),
    );
    return null;
  }

  @override
  Future<FeedPage> quotes(String postId, {required String lang, String? before}) async =>
      FeedPage([for (final p in _posts) if (p.isQuote && p.quoteOf?.id == postId) p], null);

  @override
  Future<void> follow(String userId) async {
    _guard();
    if (!_me.followUnlocked) throw const ApiException(403, 'not_allowed');
    _following.add(userId);
  }

  @override
  Future<void> unfollow(String userId) async {
    _following.remove(userId);
    _alerts.remove(userId);
    _reserved.remove(userId);
  }

  int _daysOf(String id) => writerDays[id] ?? _demoWriters[id]?.$1 ?? 23;

  @override
  Future<bool> reserveFollow(String userId) async {
    _guard();
    if (_me.followUnlocked && _daysOf(userId) >= 10) {
      _following.add(userId);
      return true;
    }
    _reserved.add(userId);
    return false;
  }

  @override
  Future<void> cancelReservation(String userId) async => _reserved.remove(userId);

  final Set<String> _alerts = {};

  @override
  Future<void> setPostAlerts(String userId, bool on) async {
    if (!_following.contains(userId)) throw const ApiException(404, 'not_following');
    on ? _alerts.add(userId) : _alerts.remove(userId);
  }

  /// A new post by someone else, as if they just wrote it. For trying out the
  /// new-posts button and alerts.
  void arrive(Post post) {
    _posts.insert(0, post);
    if (_alerts.contains(post.authorId)) {
      notificationItems.insert(
        0,
        AppNotification(
          kind: 'post',
          at: post.createdAt,
          actorId: post.authorId,
          actorHandle: post.authorHandle,
          actorName: post.authorName,
          postId: post.id,
          excerpt: post.body.length > 60 ? post.body.substring(0, 60) : post.body,
        ),
      );
    }
  }

  /// Set to make the next guarded action ask for a typing check, as the
  /// server does when activity looks automated.
  bool wantsHumanCheck = false;

  void _guard() {
    if (wantsHumanCheck) throw const ApiException(428, 'human_check');
  }

  static const demoCheckPhrase = '오늘 하늘은 어제보다 조금 더 맑다';

  @override
  Future<Post> post(String postId, {required String lang}) async =>
      _posts.firstWhere((p) => p.id == postId, orElse: () => throw const ApiException(404, 'not_found'));

  @override
  Future<void> setBookmark(String postId, bool saved) async {
    final i = _posts.indexWhere((p) => p.id == postId);
    if (i < 0) throw const ApiException(404, 'not_found');
    _posts[i] = _posts[i].copyWith(bookmarked: saved);
    _savedOrder.remove(postId);
    if (saved) _savedOrder.insert(0, postId);
  }

  final List<String> _savedOrder = [];

  @override
  Future<List<Post>> bookmarks({required String lang}) async => [
    for (final id in _savedOrder) ..._posts.where((p) => p.id == id),
  ];

  @override
  Future<List<PersonHit>> searchPeople(String query) async {
    final q = query.replaceFirst('@', '').toLowerCase();
    final seen = <String>{};
    return [
      for (final p in _posts)
        if (!p.isMine &&
            !_blocked.containsKey(p.authorId) &&
            (p.authorHandle.toLowerCase().contains(q) || p.authorName.toLowerCase().contains(q)) &&
            seen.add(p.authorId))
          PersonHit(id: p.authorId, handle: p.authorHandle, displayName: p.authorName),
    ];
  }

  /// No embeddings here: posts that share a word with the query.
  @override
  Future<List<Post>> searchPosts(String query, {required String lang}) async {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.length > 1).toList();
    return [
      for (final p in _posts)
        if (!_blocked.containsKey(p.authorId) && words.any((w) => p.body.toLowerCase().contains(w))) p,
    ];
  }

  @override
  Future<String> exportData() async => const JsonEncoder.withIndent('  ').convert({
    'profile': {'handle': _me.handle, 'displayName': _me.displayName, 'bio': _me.bio},
    'posts': [
      for (final p in _posts.where((p) => p.isMine))
        {'id': p.id, 'body': p.body, 'createdAt': p.createdAt.toIso8601String()},
    ],
  });

  @override
  Future<String> humanCheckPhrase(String lang) async => demoCheckPhrase;

  @override
  Future<void> passHumanCheck(String text, TypingSession session) async {
    if (text.trim() != demoCheckPhrase || session.events.isEmpty) throw const ApiException(400, 'not_human');
    wantsHumanCheck = false;
  }

  // ---- Growth: sharing, invites, the daily question and the admin side ----

  SharingSettings _sharing = const SharingSettings();
  final Set<String> excludedPosts = {};
  String? recordedSource;
  final Map<String, PromoItem> _promo = {};
  final Map<String, AdminQuestion> _questions = {};
  final List<LinkStat> _links = [
    const LinkStat(code: '*', channel: 'invite', clicks: 42, signups: 9, active7: 6),
    const LinkStat(code: 'disquiet', channel: 'community', label: '디스콰이엇 런칭', clicks: 120, signups: 14, active7: 8),
  ];
  final List<AuditEntry> _audit = [];

  /// Today's question in the demo, or none.
  DailyQuestion? question = const DailyQuestion(
    ko: '오늘 가장 오래 생각한 사람은 누구인가요?',
    en: 'Who did you think about most today?',
  );

  void _log(String action, String target) => _audit.insert(
    0,
    AuditEntry(id: '${_audit.length}', adminHandle: _me.handle, action: action, targetId: target, at: _clock()),
  );

  @override
  Future<SharingSettings> sharing() async => _sharing;

  @override
  Future<SharingSettings> setSharing({required bool shareOk, required bool anonymous}) async =>
      _sharing = SharingSettings(shareOk: shareOk, anonymous: anonymous);

  @override
  Future<void> setPostSharing(String postId, {required bool excluded}) async {
    final i = _posts.indexWhere((p) => p.id == postId && p.authorId == _me.id);
    if (i < 0) throw const ApiException(404, 'not_found');
    excluded ? excludedPosts.add(postId) : excludedPosts.remove(postId);
    _posts[i] = _posts[i].copyWith(shareExcluded: excluded);
  }

  @override
  Future<Invite> invite() async => const Invite(code: 'SAENG2K7', url: 'https://saenggak.app/i/SAENG2K7');

  @override
  Future<void> recordSource(String code) async {
    if (code.toUpperCase() != 'SAENG2K7' && code.toLowerCase() != 'disquiet') {
      throw const ApiException(404, 'unknown_code');
    }
    recordedSource = code;
  }

  /// Devices registered for push in the demo, token to platform.
  final Map<String, String> pushTokens = {};
  PushSettings _push = const PushSettings();

  @override
  Future<void> registerPush(String token, String platform) async => pushTokens[token] = platform;

  @override
  Future<void> unregisterPush(String token) async => pushTokens.remove(token);

  @override
  Future<PushSettings> pushSettings() async => _push;

  @override
  Future<PushSettings> setPushSettings(PushSettings settings) async => _push = settings;

  @override
  Future<DailyQuestion?> todayQuestion() async => question;

  @override
  Future<Dashboard> adminDashboard({int days = 30}) async {
    final today = _clock();
    return Dashboard(
      days: [
        for (var i = days - 1; i >= 0; i--)
          DashboardDay(
            day: localDateOf(today.subtract(Duration(days: i))),
            signups: 3 + (i * 7) % 11,
            posts: 8 + (i * 5) % 17,
            empathies: 20 + (i * 13) % 31,
            activePeople: 10 + (i * 3) % 9,
          ),
      ],
      d1: const Retention(rate: 0.46, cohort: 210),
      d7: const Retention(rate: 0.27, cohort: 160),
      d30: const Retention(rate: 0.14, cohort: 60),
      sources: const [
        SourceStat(channel: 'direct', signups: 140, active7: 31),
        SourceStat(channel: 'promo', signups: 22, active7: 9),
        SourceStat(channel: 'community', signups: 14, active7: 8),
        SourceStat(channel: 'invite', signups: 9, active7: 6),
      ],
    );
  }

  @override
  Future<List<AuditEntry>> adminAudit({DateTime? before}) async => List.of(_audit);

  void _seedPromo() {
    if (_promo.isNotEmpty) return;
    for (final p in _posts.where((p) => p.authorId != _me.id).take(3)) {
      final id = 'promo-${p.id}';
      _promo[id] = PromoItem(
        id: id,
        status: 'pending',
        caption: p.lang == 'ko'
            ? '오늘 생각에서 많은 공감을 받은 생각입니다. 당신의 생각도 직접 써 보세요. #생각 #오늘의생각'
            : 'One of today’s most felt thoughts on Saenggak. Write your own, by hand. #saenggak',
        linkCode: 'p-${p.id}',
        post: PromoPost(
          body: p.body,
          lang: p.lang,
          authorHandle: p.authorHandle,
          authorName: p.authorName,
          empathyCount: p.empathyCount,
          typingMs: p.typingTime.inMilliseconds,
        ),
      );
    }
  }

  static const _tabs = {
    'pending': ['pending'],
    'scheduled': ['approved', 'failed', 'takedown'],
    'done': ['posted', 'skipped', 'withdrawn'],
  };

  @override
  Future<PromoPage> promoItems(String tab) async {
    _seedPromo();
    final statuses = _tabs[tab] ?? const ['pending'];
    return PromoPage(_promo.values.where((i) => statuses.contains(i.status)).toList(), const []);
  }

  @override
  Future<int> runPromoPick() async {
    final before = _promo.length;
    _seedPromo();
    return _promo.length - before;
  }

  /// The last card image an admin approved, for tests.
  Uint8List? lastCard;

  @override
  Future<void> decidePromo(
    String itemId, {
    required bool approve,
    String? caption,
    Uint8List? png,
    DateTime? at,
  }) async {
    final i = _promo[itemId];
    if (i == null) throw const ApiException(404, 'not_found');
    if (png != null) lastCard = png;
    _promo[itemId] = PromoItem(
      id: i.id,
      status: approve ? 'approved' : 'skipped',
      caption: caption ?? i.caption,
      linkCode: i.linkCode,
      post: i.post,
      scheduledFor: approve ? (at ?? _clock().add(const Duration(hours: 3))) : null,
    );
    _log(approve ? 'promo_approve' : 'promo_skip', itemId);
  }

  @override
  Future<void> markPromo(String itemId, String status) async {
    final i = _promo[itemId];
    if (i == null) throw const ApiException(404, 'not_found');
    _promo[itemId] = PromoItem(id: i.id, status: status, caption: i.caption, linkCode: i.linkCode, post: i.post);
    _log('promo_$status', itemId);
  }

  @override
  Future<List<LinkStat>> linkStats() async => List.of(_links);

  @override
  Future<void> createLink({required String code, required String channel, String label = ''}) async {
    if (_links.any((l) => l.code == code)) throw const ApiException(409, 'taken');
    _links.add(LinkStat(code: code, channel: channel, label: label));
    _log('link_code', code);
  }

  @override
  Future<List<AdminQuestion>> adminQuestions() async {
    if (_questions.isEmpty) {
      final today = _clock();
      const drafts = [
        ('요즘 자주 듣는 노래에 담긴 기억은?', 'What memory lives in a song you play a lot lately?'),
        ('어릴 때 살던 동네에서 가장 먼저 떠오르는 곳은?', 'What place comes first to mind from where you grew up?'),
        ('오늘 누군가에게 고마웠던 순간은?', 'When were you grateful to someone today?'),
      ];
      for (var i = 0; i < drafts.length; i++) {
        final day = localDateOf(today.add(Duration(days: i + 1)));
        _questions[day] = AdminQuestion(day: day, textKo: drafts[i].$1, textEn: drafts[i].$2, approved: i == 0);
      }
    }
    return _questions.values.toList()..sort((a, b) => a.day.compareTo(b.day));
  }

  @override
  Future<AdminQuestion> saveQuestion(
    String day, {
    required String textKo,
    required String textEn,
    required bool approve,
  }) async {
    _log(approve ? 'question_approved' : 'question_draft', day);
    return _questions[day] = AdminQuestion(day: day, textKo: textKo, textEn: textEn, approved: approve);
  }

  /// What the demo server says about versions; tests may change it.
  AppVersions demoVersions = const AppVersions();

  @override
  Future<AppVersions?> appVersions() async => demoVersions;

  @override
  Future<AppVersions> adminAppVersions() async => demoVersions;

  @override
  Future<AppVersions> saveAppVersions(AppVersions versions) async {
    _log('app_version', _me.id);
    return demoVersions = versions;
  }

  // ---- Outreach ----

  /// People with a profile, for the goals page; tests may change it.
  int demoUsers = 42;
  final List<Persona> _personas = [
    const Persona(
      id: 'ps-1',
      name: '20대 필사러',
      ageBand: '20대',
      gender: 'female',
      interests: ['필사', '독서', '문구'],
      description: '좋아하는 문장을 노트에 옮겨 적고, 인스타그램에 사진을 올리는 사람들',
      why: '손으로 쓰는 감각을 좋아하고, 짧은 글을 매일 남기는 습관이 있어요.',
      keywords: ['필사', '오늘의문장', '필사스타그램'],
      status: 'active',
      places: 2,
      clicks: 14,
      signups: 3,
      active7: 2,
    ),
  ];
  final Map<String, List<OutreachPlace>> _places = {
    'ps-1': [
      const OutreachPlace(
        id: 'pl-1',
        personaId: 'ps-1',
        kind: 'hashtag',
        name: '필사스타그램',
        url: 'https://www.instagram.com/explore/tags/필사스타그램/',
        source: 'claude',
        note: '필사 노트 사진에 문장을 함께 올리는 해시태그예요.',
      ),
      const OutreachPlace(
        id: 'pl-2',
        personaId: 'ps-1',
        kind: 'youtube',
        name: '밤의 필사',
        url: 'https://www.youtube.com/@example',
        audience: '구독자 3.2만명',
        source: 'youtube',
        verified: true,
        status: 'drafted',
        draft: '[제휴 제안] 안녕하세요, 생각 팀입니다.',
        linkCode: 'o-demo01',
        clicks: 14,
        signups: 3,
      ),
    ],
  };

  @override
  Future<GoalProgress> adminGoals() async => GoalProgress(
    users: demoUsers,
    active7: (demoUsers * 0.4).round(),
    signups14: 21,
    reached: [demoUsers >= 10 ? _clock().subtract(const Duration(days: 9)) : null, null, null, null],
  );

  @override
  Future<List<Persona>> personas({String? status}) async => [
    for (final p in _personas)
      if (status == 'all' || (status == null ? p.status != 'archived' : p.status == status))
        p.copyWith(places: _places[p.id]?.length ?? 0),
  ];

  @override
  Future<int> suggestPersonas({int count = 4}) async {
    const ideas = [
      ('30대 퇴근길 기록러', '30대', 'any', '하루를 마치며 짧게 정리하는 직장인'),
      ('대학생 글쓰기 동아리', '20대 초반', 'any', '글쓰기 수업과 동아리에서 짧은 글을 쓰는 학생'),
      ('40대 마음 일기', '40대', 'female', '육아와 일 사이에 자기 마음을 적고 싶은 사람'),
      ('감성 글귀 팔로워', '10대 후반~20대', 'any', '글귀 계정을 팔로우하며 공감하는 사람'),
    ];
    var added = 0;
    for (final (name, age, gender, description) in ideas.take(count)) {
      if (_personas.any((p) => p.name == name)) continue;
      _personas.add(
        Persona(
          id: 'ps-${_personas.length + 1}',
          name: name,
          ageBand: age,
          gender: gender,
          description: description,
          why: '하루 한 줄을 직접 쓰는 앱이 맞는 사람들이에요.',
          keywords: [name.split(' ').first],
        ),
      );
      added++;
    }
    return added;
  }

  @override
  Future<String> savePersona(Map<String, dynamic> form, {String? id}) async {
    final next = Persona(
      id: id ?? 'ps-${_personas.length + 1}',
      name: form['name'] as String,
      ageBand: form['ageBand'] as String? ?? '',
      gender: form['gender'] as String? ?? 'any',
      interests: (form['interests'] as List? ?? const []).cast<String>(),
      description: form['description'] as String? ?? '',
      why: form['why'] as String? ?? '',
      keywords: (form['keywords'] as List? ?? const []).cast<String>(),
      status: id == null ? 'active' : _personas.firstWhere((p) => p.id == id).status,
    );
    final at = _personas.indexWhere((p) => p.id == id);
    if (at < 0) {
      _personas.add(next);
    } else {
      _personas[at] = next;
    }
    return next.id;
  }

  @override
  Future<void> setPersonaStatus(String id, String status) async {
    final at = _personas.indexWhere((p) => p.id == id);
    if (at < 0) throw const ApiException(404, 'not_found');
    _personas[at] = _personas[at].copyWith(status: status);
    _log('persona_$status', id);
  }

  @override
  Future<PersonaPlaces> personaPlaces(String personaId) async {
    final p = _personas.firstWhere((p) => p.id == personaId, orElse: () => throw const ApiException(404, 'not_found'));
    final places = _places[personaId] ?? const [];
    return PersonaPlaces(p.copyWith(places: places.length), List.of(places), [
      if (_searchKeys.youtube) 'youtube',
      if (_searchKeys.naver) 'naver',
    ]);
  }

  var _searchKeys = const SearchKeys();
  OutreachSender? _sender;

  @override
  Future<OutreachSender?> outreachSender() async => _sender;

  @override
  Future<OutreachSender> saveOutreachSender(OutreachSender sender) async {
    if (sender.name.trim().isEmpty || sender.role.trim().isEmpty || !sender.email.contains('@')) {
      throw const ApiException(400, 'bad_request');
    }
    return _sender = OutreachSender(
      name: sender.name.trim(),
      role: sender.role.trim(),
      company: sender.company.trim().isEmpty ? 'JMB Corporation' : sender.company.trim(),
      email: sender.email.trim(),
    );
  }

  @override
  Future<SearchKeys> searchKeys() async => _searchKeys;

  @override
  Future<SearchKeys> saveSearchKeys({String? youtubeApiKey, String? naverClientId, String? naverClientSecret}) async {
    final naver = naverClientId ?? naverClientSecret;
    _searchKeys = SearchKeys(
      youtube: youtubeApiKey == null ? _searchKeys.youtube : youtubeApiKey.isNotEmpty,
      naver: naver == null ? _searchKeys.naver : naver.isNotEmpty,
    );
    return _searchKeys;
  }

  @override
  Future<FindReport> findPlaces(String personaId) async {
    final p = _personas.firstWhere((p) => p.id == personaId);
    final list = _places.putIfAbsent(personaId, () => []);
    var added = 0;
    for (final k in p.keywords.isEmpty ? [p.name] : p.keywords) {
      if (list.any((x) => x.kind == 'hashtag' && x.name == k)) continue;
      list.add(
        OutreachPlace(
          id: 'pl-n${_next++}',
          personaId: personaId,
          kind: 'hashtag',
          name: k,
          url: 'https://www.instagram.com/explore/tags/$k/',
          source: 'claude',
        ),
      );
      added++;
    }
    return FindReport(added: added, found: {'claude': added});
  }

  @override
  Future<void> addPlace(
    String personaId, {
    required String kind,
    required String name,
    String url = '',
    String audience = '',
    String note = '',
  }) async {
    final list = _places.putIfAbsent(personaId, () => []);
    if (list.any((x) => x.kind == kind && x.name == name)) throw const ApiException(409, 'taken');
    list.add(
      OutreachPlace(
        id: 'pl-n${_next++}',
        personaId: personaId,
        kind: kind,
        name: name,
        url: url,
        audience: audience,
        note: note,
        verified: true,
      ),
    );
  }

  @override
  Future<void> updatePlace(String placeId, {String? status, String? draft}) async {
    for (final list in _places.values) {
      final at = list.indexWhere((x) => x.id == placeId);
      if (at >= 0) {
        list[at] = list[at].copyWith(status: status, draft: draft);
        if (status != null) _log('place_$status', placeId);
        return;
      }
    }
    throw const ApiException(404, 'not_found');
  }

  @override
  Future<({String draft, String link})> draftOutreach(String placeId) async {
    for (final list in _places.values) {
      final at = list.indexWhere((x) => x.id == placeId);
      if (at < 0) continue;
      final place = list[at];
      final code = place.linkCode ?? 'o-demo${_next++}';
      final link = 'https://saenggak.app/i/$code';
      final me = _sender;
      final sign = me == null
          ? '생각(Saenggak) 팀 드림'
          : '${me.name} 드림\n${me.role} · ${me.company} (생각 Saenggak)\n${me.email} · saenggak.app';
      final draft =
          '제목: [제휴 문의] ${place.name}을 보고 연락드립니다\n\n'
          '${place.name}님, 안녕하세요. 하루 한 줄을 직접 손으로 쓰는 앱 "생각"을 만들고 있습니다. ${place.name}에서 좋은 문장을 나누시는 걸 보고 연락드려요.\n\n$link\n\n$sign';
      list[at] = place.copyWith(draft: draft, linkCode: code, status: place.status == 'new' ? 'drafted' : null);
      return (draft: draft, link: link);
    }
    throw const ApiException(404, 'not_found');
  }

  // ---- Promo videos ----

  late final Map<String, PromoVideo> _videos = {for (final v in _sampleVideos(_clock())) v.id: v};
  VideoAutoSettings _videoSettings = const VideoAutoSettings();

  static const _videoTabs = {
    'review': ['rendered'],
    'scheduled': ['approved', 'failed'],
    'done': ['posted', 'skipped', 'expired'],
  };

  PromoVideo _videoWith(PromoVideo v, {required String status, String? caption, DateTime? at, bool clearAt = false}) =>
      PromoVideo(
        id: v.id,
        day: v.day,
        template: v.template,
        status: status,
        lines: v.lines,
        question: v.question,
        caption: caption ?? v.caption,
        linkCode: v.linkCode,
        personaName: v.personaName,
        videoUrl: v.videoUrl,
        posterUrl: v.posterUrl,
        score: v.score,
        blockers: v.blockers,
        parts: v.parts,
        notes: v.notes,
        durationS: v.durationS,
        scheduledFor: clearAt ? null : (at ?? v.scheduledFor),
        posted: v.posted,
        clicks: v.clicks,
        signups: v.signups,
      );

  @override
  Future<VideoPage> promoVideos(String tab) async {
    final statuses = _videoTabs[tab] ?? const ['rendered'];
    final items = _videos.values.where((v) => statuses.contains(v.status)).toList()
      ..sort((a, b) => (b.score ?? -1).compareTo(a.score ?? -1));
    return VideoPage(items, const [], _videoSettings);
  }

  @override
  Future<void> decideVideo(String id, {required bool approve, String? caption, DateTime? at}) async {
    final v = _videos[id];
    if (v == null || !const ['rendered', 'approved', 'failed'].contains(v.status)) {
      throw const ApiException(404, 'not_found');
    }
    _videos[id] = _videoWith(
      v,
      status: approve ? 'approved' : 'skipped',
      caption: caption,
      at: approve ? (at ?? _clock().add(const Duration(hours: 6))) : null,
      clearAt: !approve,
    );
    _log(approve ? 'video_approve' : 'video_skip', id);
  }

  @override
  Future<void> markVideo(String id, String status) async {
    final v = _videos[id];
    if (v == null) throw const ApiException(404, 'not_found');
    _videos[id] = _videoWith(v, status: status, clearAt: status == 'rendered');
    _log('video_$status', id);
  }

  @override
  Future<VideoAutoSettings> saveVideoSettings(VideoAutoSettings settings) async {
    _videoSettings = settings.copyWith(
      threshold: settings.threshold.clamp(50, 100),
      perDay: settings.perDay.clamp(1, 5),
      channels: videoChannels.where(settings.channels.contains).toList(),
    );
    _log(settings.enabled ? 'video_auto_on' : 'video_auto_off', _me.id);
    return _videoSettings;
  }

  late final Map<String, VideoAccount> _accounts = {
    for (final c in videoAccountChannels)
      c: VideoAccount(channel: c, redirectUri: 'https://saenggak.app/admin/connect/$c'),
  };

  VideoAccount _account(String channel) => _accounts[channel] ?? (throw const ApiException(400, 'bad_request'));

  VideoAccount _setAccount(VideoAccount a, {String? clientId, bool? hasApp, bool? connected, String? account}) =>
      _accounts[a.channel] = VideoAccount(
        channel: a.channel,
        clientId: clientId ?? a.clientId,
        hasApp: hasApp ?? a.hasApp,
        connected: connected ?? a.connected,
        account: (connected ?? a.connected) ? (account ?? a.account) : null,
        redirectUri: a.redirectUri,
      );

  @override
  Future<List<String>> publishVideoNow(String id, {String? caption}) async {
    final targets = _videoSettings.channels
        .where((c) => videoAccountChannels.contains(c) && _accounts[c]!.connected)
        .toList();
    if (targets.isEmpty) throw const ApiException(409, 'no_channel');
    await decideVideo(id, approve: true, caption: caption, at: _clock());
    return targets;
  }

  @override
  Future<({String status, String? failReason})> tiktokVideoStatus(String id) async {
    if (_videos[id]?.posted['tiktok'] == null) throw const ApiException(404, 'not_found');
    return (status: 'SEND_TO_USER_INBOX', failReason: null);
  }

  @override
  Future<List<VideoAccount>> videoAccounts() async => [for (final c in videoAccountChannels) _accounts[c]!];

  @override
  Future<VideoAccount> saveVideoApp(String channel, {required String clientId, required String clientSecret}) async {
    final a = _account(channel);
    if (clientId.trim().length < 8 || clientSecret.trim().length < 8) throw const ApiException(400, 'bad_request');
    final changed = a.clientId != clientId.trim();
    return _setAccount(a, clientId: clientId.trim(), hasApp: true, connected: changed ? false : null);
  }

  /// The demo has no Google or TikTok: the sign-in page is the return address itself.
  @override
  Future<Uri> startVideoConnect(String channel) async {
    final a = _account(channel);
    if (!a.hasApp) throw const ApiException(409, 'no_app');
    return Uri.parse('${a.redirectUri}?code=demo&state=demo');
  }

  @override
  Future<VideoAccount> finishVideoConnect(String channel, {required String code, required String state}) async {
    final a = _account(channel);
    if (!a.hasApp) throw const ApiException(409, 'no_app');
    if (state != 'demo') throw const ApiException(409, 'bad_state');
    _log('video_account_connect', channel);
    return _setAccount(a, connected: true, account: channel == 'youtube' ? '생각 Saenggak' : 'saenggak.app');
  }

  @override
  Future<VideoAccount> disconnectVideoAccount(String channel) async => _setAccount(_account(channel), connected: false);

  @override
  Future<VideoAccount> saveInstagramToken(String token) async {
    if (token.trim().length < 20) throw const ApiException(409, 'bad_token');
    _log('video_account_connect', 'instagram');
    return _setAccount(_account('instagram'), connected: true, account: 'saenggak80');
  }
}

List<PromoVideo> _sampleVideos(DateTime now) {
  final day = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  return [
    PromoVideo(
      id: 'vid-1',
      day: day,
      template: 'rain-window',
      status: 'rendered',
      lines: const ['퇴근길 버스 창가에', '빗방울을 세다가', '오늘도 잘 버텼다고'],
      question: '오늘 나에게 해준 말은?',
      caption: '오늘 하루, 스스로에게 해 준 말이 있나요? 생각에 직접 손으로 남겨 보세요. #생각 #하루한줄 #오늘의질문',
      linkCode: 'v-demo01',
      personaName: '퇴근길 직장인',
      score: 91,
      parts: const {'hook': 9, 'warmth': 9, 'clarity': 9, 'brand': 8, 'safety': 10},
      notes: '첫 장면이 차분해서 멈추게 돼요. 마지막 줄이 조금 더 짧으면 좋겠어요.',
      durationS: 18,
    ),
    PromoVideo(
      id: 'vid-2',
      day: day,
      template: 'paper-boats',
      status: 'rendered',
      lines: const ['걱정 하나를 접어', '종이배로 띄웠다'],
      question: '오늘 흘려보낸 걱정은?',
      caption: '오늘 흘려보내고 싶은 걱정을 한 줄로. #생각 #하루한줄',
      linkCode: 'v-demo02',
      score: 74,
      blockers: const ['readability'],
      parts: const {'hook': 7, 'warmth': 8, 'clarity': 4, 'brand': 8, 'safety': 10},
      notes: '물결 위 글자가 배경과 겹쳐 읽기 어려워요.',
      durationS: 18,
    ),
    PromoVideo(
      id: 'vid-0',
      day: day,
      template: 'night-lights',
      status: 'posted',
      lines: const ['불 켜진 창마다', '누군가의 생각이'],
      question: '오늘 마음에 남은 한 장면은?',
      caption: '같은 밤, 같은 질문. #생각 #오늘의질문',
      linkCode: 'v-demo00',
      score: 88,
      parts: const {'hook': 8, 'warmth': 9, 'clarity': 9, 'brand': 9, 'safety': 10},
      durationS: 18,
      scheduledFor: now.subtract(const Duration(hours: 20)),
      posted: const {'youtube': 'demo', 'instagram': 'demo', 'tiktok': 'demo'},
      clicks: 38,
      signups: 4,
    ),
  ];
}

/// Three-word windows within each sentence, for the demo only. The server
/// strips Korean particles and skips filler words.
List<String> demoPhrases(String text) {
  final out = <String>[];
  for (final sentence in text.split(RegExp(r'[.!?\n]+'))) {
    final words = sentence
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), ''))
        .where((w) => w.isNotEmpty)
        .toList();
    for (var k = 0; k + 3 <= words.length; k += 3) {
      out.add(words.sublist(k, k + 3).join(' '));
    }
  }
  return out;
}

List<Post> _samplePosts(DateTime now) => [
  Post(
    id: 'p1',
    authorId: 'u-yoonseo-friend',
    authorName: '서하',
    authorHandle: 'seoha',
    body: '오늘은 아무 말도 하지 않은 시간이 가장 길었다. 그런데 이상하게 그 시간에 나를 가장 많이 들은 것 같다.',
    lang: 'ko',
    createdAt: now.subtract(const Duration(hours: 2)),
    typingTime: const Duration(minutes: 2, seconds: 18),
    empathyCount: 24,
    authorLevel: 4,
    authorLastPostAt: now.subtract(const Duration(hours: 2)),
  ),
  Post(
    id: 'p2',
    authorId: 'u-daniel',
    authorName: 'Daniel',
    authorHandle: 'daniel.k',
    body: "We don't move because we are sure. We become sure after we move.",
    translation: '우리는 확신이 있어서 움직이는 게 아니라, 움직이고 나서야 확신을 만든다고 생각한다.',
    lang: 'en',
    createdAt: now.subtract(const Duration(hours: 3)),
    typingTime: const Duration(minutes: 1, seconds: 5),
    empathyCount: 9,
    empathizedByMe: true,
    authorLevel: 2,
    authorLastPostAt: now.subtract(const Duration(days: 3)),
  ),
  Post(
    id: 'p3',
    authorId: 'u-haru',
    authorName: '하루',
    authorHandle: 'haru',
    body: '지하철에서 모르는 사람이 내 어깨에 기대 잠들었다. 깨우지 않았다. 나도 그렇게 기대고 싶었던 날이 있었으니까.',
    lang: 'ko',
    createdAt: now.subtract(const Duration(hours: 5)),
    typingTime: const Duration(minutes: 3, seconds: 41),
    empathyCount: 51,
    authorLevel: 5,
    authorLastPostAt: now.subtract(const Duration(hours: 5)),
  ),
];

/// Writing days and posts of the sample writers, to match their levels.
const _demoWriters = {'u-yoonseo-friend': (120, 180), 'u-daniel': (12, 15), 'u-haru': (400, 620)};
