/// The admin's outreach: user-count goals, personas (groups of likely users),
/// the places they gather, and a message draft for each place.
library;

int _int(Object? v) => (v as num? ?? 0).toInt();
List<String> _strings(Object? v) => (v as List? ?? const []).cast<String>();

class GoalProgress {
  const GoalProgress({
    this.goals = const [10, 100, 1000, 10000],
    required this.users,
    this.active7 = 0,
    this.signups14 = 0,
    this.reached = const [null, null, null, null],
  });

  factory GoalProgress.fromJson(Map<String, dynamic> j) => GoalProgress(
    goals: (j['goals'] as List? ?? const [10, 100, 1000, 10000]).map(_int).toList(),
    users: _int(j['users']),
    active7: _int(j['active7']),
    signups14: _int(j['signups14']),
    reached: [for (final r in j['reached'] as List? ?? const []) r == null ? null : DateTime.parse(r as String)],
  );

  final List<int> goals;
  final int users;

  /// People who posted or gave 공감 in the last 7 days.
  final int active7;
  final int signups14;

  /// When each goal was reached, in the order of [goals].
  final List<DateTime?> reached;

  /// The first goal not yet reached, or null past the last one.
  int? get next {
    for (final g in goals) {
      if (users < g) return g;
    }
    return null;
  }

  /// Sign-ups a day over the last two weeks.
  double get pace => signups14 / 14;

  /// Days to the next goal at the current pace; null without a pace or a goal.
  int? get daysToNext {
    final n = next;
    if (n == null || pace <= 0) return null;
    return ((n - users) / pace).ceil();
  }
}

const personaGenders = ['any', 'female', 'male'];

class Persona {
  const Persona({
    required this.id,
    required this.name,
    this.ageBand = '',
    this.gender = 'any',
    this.interests = const [],
    this.description = '',
    this.why = '',
    this.keywords = const [],
    this.status = 'suggested',
    this.places = 0,
    this.contacted = 0,
    this.clicks = 0,
    this.signups = 0,
    this.active7 = 0,
  });

  factory Persona.fromJson(Map<String, dynamic> j) => Persona(
    id: j['id'] as String,
    name: j['name'] as String,
    ageBand: j['ageBand'] as String? ?? '',
    gender: j['gender'] as String? ?? 'any',
    interests: _strings(j['interests']),
    description: j['description'] as String? ?? '',
    why: j['why'] as String? ?? '',
    keywords: _strings(j['keywords']),
    status: j['status'] as String? ?? 'suggested',
    places: _int(j['places']),
    contacted: _int(j['contacted']),
    clicks: _int(j['clicks']),
    signups: _int(j['signups']),
    active7: _int(j['active7']),
  );

  final String id;
  final String name;
  final String ageBand;

  /// any, female or male.
  final String gender;
  final List<String> interests;
  final String description;
  final String why;
  final List<String> keywords;

  /// suggested, active or archived.
  final String status;
  final int places;
  final int contacted;
  final int clicks;
  final int signups;
  final int active7;

  Map<String, dynamic> toForm() => {
    'name': name,
    'ageBand': ageBand,
    'gender': gender,
    'interests': interests,
    'description': description,
    'why': why,
    'keywords': keywords,
  };

  Persona copyWith({String? status, int? places}) => Persona(
    id: id,
    name: name,
    ageBand: ageBand,
    gender: gender,
    interests: interests,
    description: description,
    why: why,
    keywords: keywords,
    status: status ?? this.status,
    places: places ?? this.places,
    contacted: contacted,
    clicks: clicks,
    signups: signups,
    active7: active7,
  );
}

const placeKinds = ['hashtag', 'youtube', 'instagram', 'tiktok', 'cafe', 'community', 'blog', 'media', 'other'];
const placeStatuses = ['new', 'drafted', 'contacted', 'replied', 'joined', 'declined', 'skipped'];

class OutreachPlace {
  const OutreachPlace({
    required this.id,
    required this.personaId,
    required this.kind,
    required this.name,
    this.url = '',
    this.audience = '',
    this.note = '',
    this.source = 'admin',
    this.verified = false,
    this.status = 'new',
    this.draft = '',
    this.linkCode,
    this.clicks = 0,
    this.signups = 0,
  });

  factory OutreachPlace.fromJson(Map<String, dynamic> j) => OutreachPlace(
    id: j['id'] as String,
    personaId: j['personaId'] as String,
    kind: j['kind'] as String,
    name: j['name'] as String,
    url: j['url'] as String? ?? '',
    audience: j['audience'] as String? ?? '',
    note: j['note'] as String? ?? '',
    source: j['source'] as String? ?? 'admin',
    verified: j['verified'] as bool? ?? false,
    status: j['status'] as String? ?? 'new',
    draft: j['draft'] as String? ?? '',
    linkCode: j['linkCode'] as String?,
    clicks: _int(j['clicks']),
    signups: _int(j['signups']),
  );

  final String id;
  final String personaId;
  final String kind;
  final String name;
  final String url;
  final String audience;
  final String note;

  /// claude, youtube, naver or admin.
  final String source;

  /// Found by a search API with real numbers, or added by an admin.
  final bool verified;
  final String status;
  final String draft;
  final String? linkCode;
  final int clicks;
  final int signups;

  OutreachPlace copyWith({String? status, String? draft, String? linkCode}) => OutreachPlace(
    id: id,
    personaId: personaId,
    kind: kind,
    name: name,
    url: url,
    audience: audience,
    note: note,
    source: source,
    verified: verified,
    status: status ?? this.status,
    draft: draft ?? this.draft,
    linkCode: linkCode ?? this.linkCode,
    clicks: clicks,
    signups: signups,
  );
}

/// One persona with its places, and the search APIs that have keys.
class PersonaPlaces {
  const PersonaPlaces(this.persona, this.places, this.finders);

  final Persona persona;
  final List<OutreachPlace> places;
  final List<String> finders;
}

/// What one search for places found.
class FindReport {
  const FindReport({required this.added, this.found = const {}, this.failed = const []});

  factory FindReport.fromJson(Map<String, dynamic> j) => FindReport(
    added: _int(j['added']),
    found: {for (final e in (j['found'] as Map? ?? const {}).entries) e.key as String: _int(e.value)},
    failed: _strings(j['failed']),
  );

  final int added;
  final Map<String, int> found;
  final List<String> failed;
}

/// Which place-search APIs have keys saved.
class SearchKeys {
  const SearchKeys({this.youtube = false, this.naver = false});

  factory SearchKeys.fromJson(Map<String, dynamic> j) =>
      SearchKeys(youtube: j['youtube'] == true, naver: j['naver'] == true);

  final bool youtube;
  final bool naver;
}

/// Who signs outreach drafts: a real name, role and company, and an address
/// that takes replies. The server adds it to every draft.
class OutreachSender {
  const OutreachSender({required this.name, required this.role, required this.company, required this.email});

  factory OutreachSender.fromJson(Map<String, dynamic> j) => OutreachSender(
    name: j['name'] as String? ?? '',
    role: j['role'] as String? ?? '',
    company: j['company'] as String? ?? '',
    email: j['email'] as String? ?? '',
  );

  final String name;
  final String role;
  final String company;
  final String email;

  Map<String, dynamic> toJson() => {'name': name, 'role': role, 'company': company, 'email': email};
}
