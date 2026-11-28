import '../l10n/l10n.dart';
import 'post.dart' show parseServerTime;

class AdminStats {
  const AdminStats({
    required this.users,
    required this.usersToday,
    required this.posts,
    required this.postsToday,
    required this.pendingReview,
    required this.suspended,
    this.openReports = 0,
  });

  factory AdminStats.fromJson(Map<String, dynamic> j) => AdminStats(
    users: (j['users'] as num).toInt(),
    usersToday: (j['usersToday'] as num).toInt(),
    posts: (j['posts'] as num).toInt(),
    postsToday: (j['postsToday'] as num).toInt(),
    pendingReview: (j['pendingReview'] as num).toInt(),
    suspended: (j['suspended'] as num).toInt(),
    openReports: (j['openReports'] as num? ?? 0).toInt(),
  );

  final int users;
  final int usersToday;
  final int posts;
  final int postsToday;
  final int pendingReview;
  final int suspended;
  final int openReports;
}

/// A blocked post waiting for an admin.
class ReviewItem {
  const ReviewItem({
    required this.id,
    this.authorId = '',
    required this.authorHandle,
    required this.authorName,
    required this.body,
    required this.createdAt,
    this.blockedReason,
    this.issues = const [],
  });

  factory ReviewItem.fromJson(Map<String, dynamic> j) => ReviewItem(
    id: j['id'] as String,
    authorId: j['authorId'] as String? ?? '',
    authorHandle: j['authorHandle'] as String,
    authorName: j['authorName'] as String,
    body: j['body'] as String,
    blockedReason: j['blockedReason'] as String?,
    issues: (j['issues'] as List? ?? const []).cast<String>(),
    createdAt: parseServerTime(j['createdAt'] as String),
  );

  final String id;
  final String authorId;
  final String authorHandle;
  final String authorName;
  final String body;
  final String? blockedReason;
  final List<String> issues;
  final DateTime createdAt;
}

class AdminUser {
  const AdminUser({
    required this.id,
    required this.handle,
    required this.displayName,
    this.bio = '',
    this.photoUrl,
    this.posts = 0,
    this.recentBlocks = 0,
    this.suspended = false,
    this.suspendedReason,
    this.suspendedUntil,
    this.createdAt,
  });

  factory AdminUser.fromJson(Map<String, dynamic> j) => AdminUser(
    id: j['id'] as String,
    handle: j['handle'] as String,
    displayName: j['displayName'] as String,
    bio: j['bio'] as String? ?? '',
    photoUrl: j['photoUrl'] as String?,
    posts: (j['posts'] as num? ?? 0).toInt(),
    recentBlocks: (j['recentBlocks'] as num? ?? 0).toInt(),
    suspended: j['suspendedAt'] != null,
    suspendedReason: j['suspendedReason'] as String?,
    suspendedUntil: _time(j['suspendedUntil']),
    createdAt: _time(j['createdAt']),
  );

  final String id;
  final String handle;
  final String displayName;
  final String bio;
  final String? photoUrl;
  final int posts;
  final int recentBlocks;
  final bool suspended;
  final String? suspendedReason;

  /// When a suspension for a set time ends; null while it is open-ended.
  final DateTime? suspendedUntil;
  final DateTime? createdAt;
}

DateTime? _time(Object? v) => v is String ? parseServerTime(v) : null;

/// A post in any state, as the admin console lists it.
class AdminPost {
  const AdminPost({
    required this.id,
    required this.authorId,
    required this.authorHandle,
    required this.authorName,
    required this.body,
    required this.status,
    required this.createdAt,
    this.removedByAdmin = false,
    this.blockedReason,
    this.empathies = 0,
    this.reports = 0,
  });

  factory AdminPost.fromJson(Map<String, dynamic> j) => AdminPost(
    id: j['id'] as String,
    authorId: j['authorId'] as String,
    authorHandle: j['authorHandle'] as String,
    authorName: j['authorName'] as String,
    body: j['body'] as String,
    status: j['status'] as String,
    removedByAdmin: j['removedByAdmin'] as bool? ?? false,
    blockedReason: j['blockedReason'] as String?,
    empathies: (j['empathies'] as num? ?? 0).toInt(),
    reports: (j['reports'] as num? ?? 0).toInt(),
    createdAt: parseServerTime(j['createdAt'] as String),
  );

  final String id;
  final String authorId;
  final String authorHandle;
  final String authorName;
  final String body;

  /// published, blocked or deleted.
  final String status;
  final bool removedByAdmin;
  final String? blockedReason;
  final int empathies;
  final int reports;
  final DateTime createdAt;
}

/// How a post's state reads in the console.
String postStatusName(AdminPost p) => switch (p.status) {
  'published' => t('공개'),
  'blocked' => t('차단'),
  _ => p.removedByAdmin ? t('관리자가 내림') : t('작성자가 지움'),
};

class AdminPostsPage {
  const AdminPostsPage(this.items, this.next);

  final List<AdminPost> items;

  /// The cursor for the next page, or null at the end.
  final String? next;
}

class AdminUserReport {
  const AdminUserReport({
    required this.id,
    required this.reason,
    required this.reporterHandle,
    required this.createdAt,
    this.note = '',
    this.postBody,
    this.resolvedAt,
  });

  factory AdminUserReport.fromJson(Map<String, dynamic> j) => AdminUserReport(
    id: j['id'] as String,
    reason: j['reason'] as String,
    note: j['note'] as String? ?? '',
    reporterHandle: j['reporterHandle'] as String,
    postBody: j['postBody'] as String?,
    createdAt: parseServerTime(j['createdAt'] as String),
    resolvedAt: _time(j['resolvedAt']),
  );

  final String id;
  final String reason;
  final String note;
  final String reporterHandle;
  final String? postBody;
  final DateTime createdAt;
  final DateTime? resolvedAt;
}

/// An admin action on the person or their posts, or a note kept on them.
class AdminLogLine {
  const AdminLogLine({required this.text, required this.at, this.adminHandle, this.note = '', this.id});

  final String? id;

  /// The action for history lines, the note itself for notes.
  final String text;
  final String note;
  final String? adminHandle;
  final DateTime at;
}

class AdminUserDetail {
  const AdminUserDetail({
    required this.user,
    this.source,
    this.followers = 0,
    this.following = 0,
    this.empathiesReceived = 0,
    this.posts = const [],
    this.reports = const [],
    this.history = const [],
    this.notes = const [],
  });

  factory AdminUserDetail.fromJson(Map<String, dynamic> j) {
    final source = j['source'] as Map<String, dynamic>?;
    return AdminUserDetail(
      user: AdminUser.fromJson(j),
      source: source == null ? null : '${source['channel']} · ${source['code']}',
      followers: (j['followers'] as num? ?? 0).toInt(),
      following: (j['following'] as num? ?? 0).toInt(),
      empathiesReceived: (j['empathiesReceived'] as num? ?? 0).toInt(),
      posts: [for (final p in j['recentPosts'] as List? ?? const []) AdminPost.fromJson(p as Map<String, dynamic>)],
      reports: [for (final r in j['reports'] as List? ?? const []) AdminUserReport.fromJson(r as Map<String, dynamic>)],
      history: [
        for (final h in (j['history'] as List? ?? const []).cast<Map<String, dynamic>>())
          AdminLogLine(
            text: h['action'] as String,
            note: h['note'] as String? ?? '',
            adminHandle: h['adminHandle'] as String?,
            at: parseServerTime(h['at'] as String),
          ),
      ],
      notes: [
        for (final n in (j['notes'] as List? ?? const []).cast<Map<String, dynamic>>())
          AdminLogLine(
            id: n['id'] as String?,
            text: n['body'] as String,
            adminHandle: n['adminHandle'] as String?,
            at: parseServerTime(n['at'] as String),
          ),
      ],
    );
  }

  final AdminUser user;

  /// Where they came from, as channel · code.
  final String? source;
  final int followers;
  final int following;
  final int empathiesReceived;
  final List<AdminPost> posts;
  final List<AdminUserReport> reports;
  final List<AdminLogLine> history;
  final List<AdminLogLine> notes;
}

/// Why the content filter held a post, in words.
String blockedReasonName(String? reason) => switch (reason) {
  'profanity' => t('욕설·비하'),
  'sexual' => t('선정적'),
  'crime' => t('범죄'),
  'spam' => t('광고·스팸'),
  'not_a_thought' => t('생각이 아님'),
  'classifier_declined' => t('필터가 판단 보류'),
  _ => t('기타'),
};

class OpenReport {
  const OpenReport({
    required this.id,
    required this.reason,
    required this.userId,
    required this.userHandle,
    required this.userName,
    required this.reporterHandle,
    required this.createdAt,
    this.note = '',
    this.postId,
    this.postBody,
    this.reportsOnUser = 1,
  });

  factory OpenReport.fromJson(Map<String, dynamic> j) => OpenReport(
    id: j['id'] as String,
    reason: j['reason'] as String,
    note: j['note'] as String? ?? '',
    userId: j['userId'] as String,
    userHandle: j['userHandle'] as String,
    userName: j['userName'] as String,
    reporterHandle: j['reporterHandle'] as String,
    postId: j['postId'] as String?,
    postBody: j['postBody'] as String?,
    reportsOnUser: (j['reportsOnUser'] as num? ?? 1).toInt(),
    createdAt: parseServerTime(j['createdAt'] as String),
  );

  final String id;
  final String reason;
  final String note;
  final String userId;
  final String userHandle;
  final String userName;
  final String reporterHandle;
  final String? postId;
  final String? postBody;
  final int reportsOnUser;
  final DateTime createdAt;
}
