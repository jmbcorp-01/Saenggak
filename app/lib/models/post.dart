import '../l10n/l10n.dart';

/// A published thought, as the reader sees it.
class Post {
  const Post({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorHandle,
    required this.body,
    required this.lang,
    required this.createdAt,
    required this.typingTime,
    required this.empathyCount,
    this.translation,
    this.editedAt,
    this.empathizedByMe = false,
    this.bookmarked = false,
    this.isMine = false,
    this.authorPhotoUrl,
    this.shareExcluded = false,
    this.authorLevel,
    this.authorLastPostAt,
    this.isQuote = false,
    this.quoteOf,
    this.quotedBy = const [],
    this.quotedByMe = false,
    this.quoteCount,
    this.quotesLastDay,
  });

  factory Post.fromJson(Map<String, dynamic> j, {required String myId}) {
    final translation = j['translation'] as Map<String, dynamic>?;
    final quoteOf = j['quoteOf'] as Map<String, dynamic>?;
    return Post(
      id: j['id'] as String,
      authorId: j['authorId'] as String,
      authorName: j['authorName'] as String,
      authorHandle: j['authorHandle'] as String,
      body: j['body'] as String,
      lang: j['lang'] as String,
      translation: translation?['body'] as String?,
      createdAt: parseServerTime(j['createdAt'] as String),
      editedAt: j['editedAt'] == null ? null : parseServerTime(j['editedAt'] as String),
      typingTime: Duration(milliseconds: (j['typingMs'] as num).toInt()),
      empathyCount: (j['empathyCount'] as num).toInt(),
      empathizedByMe: j['empathizedByMe'] as bool? ?? false,
      bookmarked: j['bookmarkedByMe'] as bool? ?? false,
      isMine: j['authorId'] == myId,
      authorPhotoUrl: j['photoUrl'] as String?,
      shareExcluded: j['shareExcluded'] as bool? ?? false,
      authorLevel: (j['authorLevel'] as num?)?.toInt(),
      authorLastPostAt: j['authorLastPostAt'] == null ? null : parseServerTime(j['authorLastPostAt'] as String),
      isQuote: j['kind'] == 'quote',
      quoteOf: quoteOf == null ? null : QuotedPost.fromJson(quoteOf),
      quotedBy: [
        for (final q in (j['quotedBy'] as List? ?? const []).cast<Map<String, dynamic>>()) Quoter.fromJson(q),
      ],
      quotedByMe: j['quotedByMe'] as bool? ?? false,
      quoteCount: (j['quoteCount'] as num?)?.toInt(),
      quotesLastDay: (j['quotesLastDay'] as num?)?.toInt(),
    );
  }

  final String id;
  final String authorId;
  final String authorName;
  final String authorHandle;

  /// The text as the author typed it.
  final String body;
  final String lang;

  /// The body in the reader's language, when it was written in another one.
  final String? translation;

  final DateTime createdAt;
  final DateTime? editedAt;
  final Duration typingTime;
  final int empathyCount;
  final bool empathizedByMe;

  /// Saved by the reader to read again.
  final bool bookmarked;
  final bool isMine;

  /// The author's profile photo, or null when they have none.
  final String? authorPhotoUrl;

  /// The reader's own post, kept out of Saenggak's accounts and public pages.
  final bool shareExcluded;

  /// The author's writer level, 1 to 5, or null from an older server.
  final int? authorLevel;

  /// When the author last published, for the avatar's recent-writing ring.
  final DateTime? authorLastPostAt;

  /// A 퍼가기 line: one typed line carrying someone else's post.
  final bool isQuote;

  /// The post a 퍼가기 line carries; null on a line when that post was deleted
  /// or is hidden from the reader.
  final QuotedPost? quoteOf;

  /// Up to three people who quoted this post. Never a count, so the feed stays quiet.
  final List<Quoter> quotedBy;

  /// The reader already quoted this post; a post is quoted once.
  final bool quotedByMe;

  /// Only on the reader's own posts: how many quoted it, and how many in the last day.
  final int? quoteCount;
  final int? quotesLastDay;

  /// Posts can be edited only until they get their first empathy. 퍼가기
  /// lines are never edited: they are deleted and written again.
  bool get editable => isMine && empathyCount == 0 && !isQuote;

  /// What the 퍼가기 button quotes: the post itself, or for a line the post it
  /// carries. Null when there is nothing the reader may quote.
  ({String id, String authorId, String authorName, String body, bool quoted})? get quoteTarget {
    if (isQuote) {
      final o = quoteOf;
      if (o == null) return null;
      return (id: o.id, authorId: o.authorId, authorName: o.authorName, body: o.body, quoted: false);
    }
    return (id: id, authorId: authorId, authorName: authorName, body: body, quoted: quotedByMe);
  }

  /// The server's cursor for the next page is this post's creation time.
  String get cursor => createdAt.toUtc().toIso8601String();

  Post copyWith({
    int? empathyCount,
    bool? empathizedByMe,
    bool? bookmarked,
    bool? shareExcluded,
    bool? quotedByMe,
    List<Quoter>? quotedBy,
  }) => Post(
    id: id,
    authorId: authorId,
    authorName: authorName,
    authorHandle: authorHandle,
    body: body,
    lang: lang,
    translation: translation,
    createdAt: createdAt,
    editedAt: editedAt,
    typingTime: typingTime,
    empathyCount: empathyCount ?? this.empathyCount,
    empathizedByMe: empathizedByMe ?? this.empathizedByMe,
    bookmarked: bookmarked ?? this.bookmarked,
    isMine: isMine,
    authorPhotoUrl: authorPhotoUrl,
    shareExcluded: shareExcluded ?? this.shareExcluded,
    authorLevel: authorLevel,
    authorLastPostAt: authorLastPostAt,
    isQuote: isQuote,
    quoteOf: quoteOf,
    quotedBy: quotedBy ?? this.quotedBy,
    quotedByMe: quotedByMe ?? this.quotedByMe,
    quoteCount: quoteCount,
    quotesLastDay: quotesLastDay,
  );

  /// The same post with its author's current name, handle and photo, after
  /// the author changed their profile.
  Post withAuthor({required String name, required String handle, required String? photoUrl}) => Post(
    id: id,
    authorId: authorId,
    authorName: name,
    authorHandle: handle,
    body: body,
    lang: lang,
    translation: translation,
    createdAt: createdAt,
    editedAt: editedAt,
    typingTime: typingTime,
    empathyCount: empathyCount,
    empathizedByMe: empathizedByMe,
    bookmarked: bookmarked,
    isMine: isMine,
    authorPhotoUrl: photoUrl,
    shareExcluded: shareExcluded,
    authorLevel: authorLevel,
    authorLastPostAt: authorLastPostAt,
    isQuote: isQuote,
    quoteOf: quoteOf,
    quotedBy: quotedBy,
    quotedByMe: quotedByMe,
    quoteCount: quoteCount,
    quotesLastDay: quotesLastDay,
  );
}

/// The post a 퍼가기 line carries, as small as the line shows it.
class QuotedPost {
  const QuotedPost({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorHandle,
    required this.body,
    required this.lang,
    required this.createdAt,
    this.translation,
    this.authorPhotoUrl,
  });

  factory QuotedPost.fromJson(Map<String, dynamic> j) {
    final translation = j['translation'] as Map<String, dynamic>?;
    return QuotedPost(
      id: j['id'] as String,
      authorId: j['authorId'] as String,
      authorName: j['authorName'] as String,
      authorHandle: j['authorHandle'] as String,
      body: j['body'] as String,
      lang: j['lang'] as String,
      createdAt: parseServerTime(j['createdAt'] as String),
      translation: translation?['body'] as String?,
      authorPhotoUrl: j['photoUrl'] as String?,
    );
  }

  /// The carried form of [post].
  factory QuotedPost.of(Post post) => QuotedPost(
    id: post.id,
    authorId: post.authorId,
    authorName: post.authorName,
    authorHandle: post.authorHandle,
    body: post.body,
    lang: post.lang,
    createdAt: post.createdAt,
    translation: post.translation,
    authorPhotoUrl: post.authorPhotoUrl,
  );

  final String id;
  final String authorId;
  final String authorName;
  final String authorHandle;
  final String body;
  final String lang;
  final DateTime createdAt;
  final String? translation;
  final String? authorPhotoUrl;
}

/// Someone who quoted a post.
class Quoter {
  const Quoter({required this.id, required this.handle, required this.name, this.photoUrl});

  factory Quoter.fromJson(Map<String, dynamic> j) => Quoter(
    id: j['id'] as String? ?? j['handle'] as String,
    handle: j['handle'] as String,
    name: j['name'] as String,
    photoUrl: j['photoUrl'] as String?,
  );

  final String id;
  final String handle;
  final String name;
  final String? photoUrl;
}

/// Postgres text timestamps ("2026-11-25 01:02:03.45+00") and ISO strings.
DateTime parseServerTime(String s) {
  var t = s.trim().replaceFirst(' ', 'T');
  // "+00" → "+00:00" so Dart accepts the offset.
  t = t.replaceFirstMapped(RegExp(r'([+-]\d{2})$'), (m) => '${m[1]}:00');
  return DateTime.parse(t);
}

/// "방금", "5분", "3시간", "2일", or a date for older posts.
String timeAgo(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return t('방금');
  if (d.inHours < 1) return t('{0}분', [d.inMinutes]);
  if (d.inDays < 1) return t('{0}시간', [d.inHours]);
  if (d.inDays < 7) return t('{0}일', [d.inDays]);
  final local = at.toLocal();
  if (AppLang.instance.value == 'en') return '${_months[local.month - 1]} ${local.day}';
  return t('{0}월 {1}일', [local.month, local.day]);
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String languageName(String code) => switch (code) {
  'en' => t('영어'),
  'ko' => t('한국어'),
  _ => code,
};
