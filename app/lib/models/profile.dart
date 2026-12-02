import 'post.dart' show parseServerTime;

/// A writer's profile and follow status.
class Profile {
  const Profile({
    required this.id,
    required this.handle,
    required this.displayName,
    this.bio = '',
    this.locale = 'ko',
    this.timeZone = 'Asia/Seoul',
    this.writingDays = 0,
    this.postCount = 0,
    this.level,
    this.lastPostAt,
    this.daysToFollow = 10,
    this.followUnlocked = false,
    this.followers = 0,
    this.following = 0,
    this.followedByMe = false,
    this.isMe = false,
    this.photoUrl,
    this.isAdmin = false,
    this.blockedByMe = false,
    this.alertsOn = false,
  });

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    handle: j['handle'] as String,
    displayName: j['displayName'] as String,
    bio: j['bio'] as String? ?? '',
    locale: j['locale'] as String? ?? 'ko',
    timeZone: j['timeZone'] as String? ?? 'Asia/Seoul',
    writingDays: (j['writingDays'] as num? ?? 0).toInt(),
    postCount: (j['postCount'] as num? ?? 0).toInt(),
    level: (j['level'] as num?)?.toInt(),
    lastPostAt: j['lastPostAt'] == null ? null : parseServerTime(j['lastPostAt'] as String),
    daysToFollow: (j['daysToFollow'] as num? ?? 10).toInt(),
    followUnlocked: j['followUnlocked'] as bool? ?? false,
    followers: (j['followers'] as num? ?? 0).toInt(),
    following: (j['following'] as num? ?? 0).toInt(),
    followedByMe: j['followedByMe'] as bool? ?? false,
    isMe: j['isMe'] as bool? ?? false,
    photoUrl: j['photoUrl'] as String?,
    isAdmin: j['isAdmin'] as bool? ?? false,
    blockedByMe: j['blockedByMe'] as bool? ?? false,
    alertsOn: j['alertsByMe'] as bool? ?? false,
  );

  final String id;
  final String handle;
  final String displayName;
  final String bio;
  final String locale;
  final String timeZone;
  final int writingDays;

  /// Published posts.
  final int postCount;

  /// Writer level, 1 to 5, or null from an older server.
  final int? level;

  /// When they last published, for the avatar's recent-writing ring.
  final DateTime? lastPostAt;
  final int daysToFollow;
  final bool followUnlocked;
  final int followers;
  final int following;
  final bool followedByMe;
  final bool isMe;

  /// The profile photo, taken with the camera. Null until one is set.
  final String? photoUrl;

  /// Only ever true on the reader's own profile, for the admin pages' entry.
  final bool isAdmin;

  /// The reader blocked this person.
  final bool blockedByMe;

  /// The reader turned on alerts for this person's new posts.
  final bool alertsOn;

  Profile copyWith({
    bool? blockedByMe,
    bool? followedByMe,
    int? followers,
    int? writingDays,
    int? postCount,
    int? level,
    DateTime? lastPostAt,
    bool? followUnlocked,
    bool? alertsOn,
  }) => Profile(
    id: id,
    handle: handle,
    displayName: displayName,
    bio: bio,
    locale: locale,
    timeZone: timeZone,
    writingDays: writingDays ?? this.writingDays,
    postCount: postCount ?? this.postCount,
    level: level ?? this.level,
    lastPostAt: lastPostAt ?? this.lastPostAt,
    daysToFollow: daysToFollow,
    followUnlocked: followUnlocked ?? this.followUnlocked,
    followers: followers ?? this.followers,
    following: following,
    followedByMe: followedByMe ?? this.followedByMe,
    isMe: isMe,
    photoUrl: photoUrl,
    isAdmin: isAdmin,
    blockedByMe: blockedByMe ?? this.blockedByMe,
    alertsOn: alertsOn ?? this.alertsOn,
  );
}
