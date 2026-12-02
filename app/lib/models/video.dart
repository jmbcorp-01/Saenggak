import 'post.dart' show parseServerTime;

/// A promo video the morning render made from one of the hand-drawn scenes,
/// with the review's score. Nothing is posted until an admin approves it,
/// or auto-posting is on and it passes.
class PromoVideo {
  const PromoVideo({
    required this.id,
    required this.day,
    required this.template,
    required this.status,
    required this.lines,
    required this.question,
    required this.caption,
    required this.linkCode,
    this.personaName,
    this.videoUrl,
    this.posterUrl,
    this.score,
    this.blockers = const [],
    this.parts = const {},
    this.notes = '',
    this.durationS,
    this.auto = false,
    this.scheduledFor,
    this.posted = const {},
    this.error,
    this.clicks = 0,
    this.signups = 0,
  });

  factory PromoVideo.fromJson(Map<String, dynamic> j) {
    final script = j['script'] as Map<String, dynamic>? ?? const {};
    final review = j['review'] as Map<String, dynamic>?;
    final checks = j['checks'] as Map<String, dynamic>? ?? const {};
    return PromoVideo(
      id: j['id'] as String,
      day: j['day'] as String? ?? '',
      template: j['template'] as String? ?? '',
      status: j['status'] as String,
      lines: (script['lines'] as List? ?? const []).map((e) => '$e').toList(),
      question: script['question'] as String? ?? '',
      caption: j['caption'] as String? ?? '',
      linkCode: j['linkCode'] as String? ?? '',
      personaName: j['personaName'] as String?,
      videoUrl: j['videoUrl'] as String?,
      posterUrl: j['posterUrl'] as String?,
      score: (j['score'] as num?)?.toInt(),
      blockers: (review?['blockers'] as List? ?? const []).map((e) => '$e').toList(),
      parts: (review?['parts'] as Map? ?? const {}).map((k, v) => MapEntry('$k', (v as num).toInt())),
      notes: review?['notes'] as String? ?? '',
      durationS: (checks['durationS'] as num?)?.toDouble(),
      auto: j['auto'] as bool? ?? false,
      scheduledFor: j['scheduledFor'] == null ? null : parseServerTime(j['scheduledFor'] as String),
      posted: (j['posted'] as Map? ?? const {}).map((k, v) => MapEntry('$k', '$v')),
      error: j['error'] as String?,
      clicks: (j['clicks'] as num? ?? 0).toInt(),
      signups: (j['signups'] as num? ?? 0).toInt(),
    );
  }

  final String id;
  final String day;
  final String template;
  final String status;
  final List<String> lines;
  final String question;
  final String caption;
  final String linkCode;
  final String? personaName;
  final String? videoUrl;
  final String? posterUrl;

  /// Out of 100, once reviewed.
  final int? score;

  /// What keeps it from going out on its own, whatever the score.
  final List<String> blockers;

  /// The review's parts, 0 to 10: hook, warmth, clarity, brand, safety.
  final Map<String, int> parts;
  final String notes;
  final double? durationS;

  /// Approved by its score, not by an admin.
  final bool auto;
  final DateTime? scheduledFor;

  /// Channel to the id of the post there.
  final Map<String, String> posted;
  final String? error;
  final int clicks;
  final int signups;
}

/// When videos may go out without an admin looking first. Off until an admin
/// turns it on.
class VideoAutoSettings {
  const VideoAutoSettings({
    this.enabled = false,
    this.threshold = 85,
    this.perDay = 1,
    this.channels = const ['youtube', 'instagram', 'tiktok', 'threads'],
  });

  factory VideoAutoSettings.fromJson(Map<String, dynamic> j) => VideoAutoSettings(
    enabled: j['enabled'] as bool? ?? false,
    threshold: (j['threshold'] as num? ?? 85).toInt(),
    perDay: (j['perDay'] as num? ?? 1).toInt(),
    channels: (j['channels'] as List? ?? const []).map((e) => '$e').toList(),
  );

  Map<String, Object> toJson() => {'enabled': enabled, 'threshold': threshold, 'perDay': perDay, 'channels': channels};

  VideoAutoSettings copyWith({bool? enabled, int? threshold, int? perDay, List<String>? channels}) => VideoAutoSettings(
    enabled: enabled ?? this.enabled,
    threshold: threshold ?? this.threshold,
    perDay: perDay ?? this.perDay,
    channels: channels ?? this.channels,
  );

  final bool enabled;

  /// The score out of 100 a video needs.
  final int threshold;

  /// At most this many a day go out on their own.
  final int perDay;

  /// Where approved videos are posted.
  final List<String> channels;
}

class VideoPage {
  const VideoPage(this.items, this.channels, this.settings);

  final List<PromoVideo> items;

  /// Saenggak's own video accounts that are connected.
  final List<String> channels;
  final VideoAutoSettings settings;
}

/// Every account a video can go to.
const videoChannels = ['youtube', 'instagram', 'tiktok', 'threads'];

/// One of Saenggak's own video accounts that the console connects by signing
/// in (YouTube and TikTok). Never carries the app's secret or the token.
class VideoAccount {
  const VideoAccount({
    required this.channel,
    this.clientId,
    this.hasApp = false,
    this.connected = false,
    this.account,
    this.redirectUri = '',
  });

  factory VideoAccount.fromJson(Map<String, dynamic> j) => VideoAccount(
    channel: j['channel'] as String,
    clientId: j['clientId'] as String?,
    hasApp: j['hasApp'] as bool? ?? false,
    connected: j['connected'] as bool? ?? false,
    account: j['account'] as String?,
    redirectUri: j['redirectUri'] as String? ?? '',
  );

  /// youtube, tiktok, threads or instagram.
  final String channel;

  /// The app's client id (YouTube), client key (TikTok) or app id (Meta).
  final String? clientId;

  /// The app's id and secret are saved.
  final bool hasApp;

  /// Signed in as the account; videos can go there.
  final bool connected;

  /// The YouTube channel's title or the TikTok name, when known.
  final String? account;

  /// The address to register in Google Cloud or TikTok for Developers.
  final String redirectUri;
}

/// The accounts the console connects by signing in.
const videoAccountChannels = ['youtube', 'tiktok', 'threads', 'instagram'];
