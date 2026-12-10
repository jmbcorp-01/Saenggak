import 'dart:typed_data';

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

/// Everything the app asks of the server. [HttpBackend] talks to the AWS API;
/// [DemoBackend] keeps sample data in memory for development and tests.
abstract class Backend {
  /// The signed-in user's id.
  String get myId;

  /// The signed-in user's profile, or null before it has been created.
  Future<Profile?> me();

  /// Throws [ApiException] with code `handle_taken` when the handle is in use.
  Future<Profile> saveProfile({
    required String handle,
    required String displayName,
    String bio = '',
    required String locale,
    required String timeZone,
  });

  /// Sets the profile photo from a JPEG taken with the camera. Throws
  /// [ApiException] whose code is the reason when the photo is turned down:
  /// `no_face`, `many_faces`, `unclear`, `inappropriate` or `bad_image`.
  /// [fromAlbum] for a photo picked from the library: it needs no face, but
  /// only a camera photo of one clear face counts as the person's face.
  Future<Profile> setPhoto(Uint8List jpeg, {bool fromAlbum = false});

  /// Takes the reader's own photo down, back to the drawn avatar.
  Future<Profile> removeMyPhoto();

  Future<Profile> user(String id);

  /// Ends the session on this device.
  Future<void> signOut();

  /// Erases the account, its posts and photo, and the sign-in. Cannot be undone.
  Future<void> deleteAccount();

  /// Reports a post (its author is reported with it) or, without [postId], a person.
  Future<void> report({String? postId, String? userId, required String reason, String note = ''});
  Future<void> block(String userId);
  Future<void> unblock(String userId);
  Future<List<BlockedUser>> blockedUsers();

  /// 공감 on the reader's posts and new followers, newest first.
  Future<NotificationsPage> notifications({String? before});
  Future<void> markNotificationsSeen();

  Future<List<OpenReport>> openReports();
  Future<void> resolveReport(String reportId, {String note = ''});

  /// Admin pages; the server answers 403 to anyone outside the admins group.
  Future<AdminStats> adminStats();
  Future<List<ReviewItem>> reviewQueue();

  /// [publish] true puts the post in the feed; false keeps it blocked.
  Future<void> reviewPost(String postId, {required bool publish});
  Future<void> removePost(String postId, {String note = ''});
  Future<List<AdminUser>> searchUsers(String query);

  /// [days] (1, 7 or 30) makes the suspension end by itself.
  Future<void> setSuspended(String userId, {required bool suspended, String reason = '', int? days});
  Future<void> removePhoto(String userId);

  /// Posts in any state for the admin console; [status] is all, published, blocked or deleted.
  Future<AdminPostsPage> adminPosts({String query = '', String status = 'all', String? authorId, String? before});

  /// Puts back a post an admin took down.
  Future<void> restorePost(String postId, {String note = ''});
  Future<AdminUserDetail> adminUser(String userId);
  Future<void> addAdminNote(String userId, String body);

  Future<FeedPage> feed({required String lang, bool following = false, String? authorId, String? before});

  Future<({bool empathized, int count})> toggleEmpathy(String postId);

  Future<PublishOutcome> publish({required String text, required TypingSession session, required String localDate});

  /// The session must record the change from the post's current text.
  Future<PublishOutcome> edit(
    String postId, {
    required String text,
    required TypingSession session,
    required String localDate,
  });

  Future<void> delete(String postId);

  /// 퍼가기: one hand-typed line on [postId], kept as the reader's own post.
  /// Null when it was saved; otherwise why not.
  Future<Rejected?> quote(String postId, {required String text, required TypingSession session});

  /// The 퍼가기 lines written on [postId], newest first.
  Future<FeedPage> quotes(String postId, {required String lang, String? before});

  /// One post, for a shared link. Throws [ApiException] 404 when it is gone.
  Future<Post> post(String postId, {required String lang});

  /// Saves the post for later, or takes it off the saved list.
  Future<void> setBookmark(String postId, bool saved);

  /// The reader's saved posts, newest saved first.
  Future<List<Post>> bookmarks({required String lang});

  /// People whose handle or name matches.
  Future<List<PersonHit>> searchPeople(String query);

  /// Posts close in meaning to [query].
  Future<List<Post>> searchPosts(String query, {required String lang});

  /// Everything stored about the reader, as JSON text.
  Future<String> exportData();

  /// A short sentence to type when activity looks automated.
  Future<String> humanCheckPhrase(String lang);

  /// Throws [ApiException] `not_human` when the typing does not pass.
  Future<void> passHumanCheck(String text, TypingSession session);

  /// Throws [ApiException] with code `not_allowed` unless both people have follow permission.
  Future<void> follow(String userId);

  /// Also cancels a 팔로우 예약.
  Future<void> unfollow(String userId);

  /// 팔로우 예약: follows now when both people may follow, otherwise waits
  /// until both have written on 10 days. Returns true when it followed now.
  Future<bool> reserveFollow(String userId);
  Future<void> cancelReservation(String userId);

  /// Alerts for a followed person's new posts. Throws [ApiException]
  /// `not_following` for someone the reader does not follow.
  Future<void> setPostAlerts(String userId, bool on);

  /// Whether Saenggak's own accounts and public pages may show the reader's posts.
  Future<SharingSettings> sharing();
  Future<SharingSettings> setSharing({required bool shareOk, required bool anonymous});

  /// Keeps one of the reader's posts out of sharing, or lets it back in.
  Future<void> setPostSharing(String postId, {required bool excluded});

  /// The reader's own invite link.
  Future<Invite> invite();

  /// Records the invite or link code a new person came with. Throws
  /// [ApiException] `unknown_code` for a code that does not exist.
  Future<void> recordSource(String code);

  /// Registers this device for push alerts. [platform] is ios, android or web.
  Future<void> registerPush(String token, String platform);

  /// Stops push alerts to this device, before signing out.
  Future<void> unregisterPush(String token);
  Future<PushSettings> pushSettings();
  Future<PushSettings> setPushSettings(PushSettings settings);

  /// The question above the editor today, if an admin approved one.
  Future<DailyQuestion?> todayQuestion();

  /// Admin pages for growth.
  Future<Dashboard> adminDashboard({int days = 30});
  Future<List<AuditEntry>> adminAudit({DateTime? before});

  /// [tab] is pending, scheduled or done.
  Future<PromoPage> promoItems(String tab);

  /// Runs the promo agent's morning pick now; returns how many posts it added.
  Future<int> runPromoPick();

  /// Approves (with the card image as PNG) or skips an item.
  Future<void> decidePromo(String itemId, {required bool approve, String? caption, Uint8List? png, DateTime? at});

  /// [status] is posted (posted by hand) or withdrawn (taken down by hand).
  Future<void> markPromo(String itemId, String status);
  Future<List<LinkStat>> linkStats();

  /// Throws [ApiException] `taken` when the code exists.
  Future<void> createLink({required String code, required String channel, String label = ''});
  Future<List<AdminQuestion>> adminQuestions();
  Future<AdminQuestion> saveQuestion(
    String day, {
    required String textKo,
    required String textEn,
    required bool approve,
  });

  /// The versions the app asks for at start. Needs no sign-in; null when
  /// the server cannot say, so the app carries on.
  Future<AppVersions?> appVersions();
  Future<AppVersions> adminAppVersions();
  Future<AppVersions> saveAppVersions(AppVersions versions);

  /// Outreach: user-count goals, personas and the places they gather.
  Future<GoalProgress> adminGoals();

  /// [status] is null for active and suggested, or archived, or all.
  Future<List<Persona>> personas({String? status});

  /// Claude suggests [count] personas, kept as suggestions; returns how many.
  Future<int> suggestPersonas({int count = 4});

  /// Adds a persona as active, or with [id] saves its form. Returns its id.
  Future<String> savePersona(Map<String, dynamic> form, {String? id});
  Future<void> setPersonaStatus(String id, String status);
  Future<PersonaPlaces> personaPlaces(String personaId);
  Future<FindReport> findPlaces(String personaId);

  /// Who signs outreach drafts, or null before it is set.
  Future<OutreachSender?> outreachSender();

  /// Throws [ApiException] `bad_request` when a field is missing or the email is not one.
  Future<OutreachSender> saveOutreachSender(OutreachSender sender);

  /// Which place-search APIs have keys. The keys never come back.
  Future<SearchKeys> searchKeys();

  /// Saves the keys given; an empty string forgets that key.
  Future<SearchKeys> saveSearchKeys({String? youtubeApiKey, String? naverClientId, String? naverClientSecret});

  /// Throws [ApiException] `taken` when the place is already listed.
  Future<void> addPlace(
    String personaId, {
    required String kind,
    required String name,
    String url = '',
    String audience = '',
    String note = '',
  });
  Future<void> updatePlace(String placeId, {String? status, String? draft});

  /// Claude drafts the message for one place, with its own invite link.
  Future<({String draft, String link})> draftOutreach(String placeId);

  /// Promo videos: [tab] is review, scheduled or done.
  Future<VideoPage> promoVideos(String tab);

  /// Approves for [at], or for tonight at 9 in Korea; or skips.
  Future<void> decideVideo(String id, {required bool approve, String? caption, DateTime? at});

  /// [status] is posted (put up by hand) or rendered (back to review).
  Future<void> markVideo(String id, String status);
  Future<VideoAutoSettings> saveVideoSettings(VideoAutoSettings settings);

  /// Approves for now and starts posting; returns where it goes.
  Future<List<String>> publishVideoNow(String id, {String? caption});

  /// Asks TikTok where an uploaded video is now (PROCESSING_UPLOAD, SEND_TO_USER_INBOX, PUBLISH_COMPLETE, FAILED).
  Future<({String status, String? failReason})> tiktokVideoStatus(String id);

  /// YouTube and TikTok: whether each app is saved and signed in.
  Future<List<VideoAccount>> videoAccounts();

  /// Saves the app made in Google Cloud (client id and secret) or TikTok for
  /// Developers (client key and secret).
  Future<VideoAccount> saveVideoApp(String channel, {required String clientId, required String clientSecret});

  /// The sign-in page to send the browser to.
  Future<Uri> startVideoConnect(String channel);

  /// What Google or TikTok sent back to /admin/connect/{channel}.
  Future<VideoAccount> finishVideoConnect(String channel, {required String code, required String state});
  Future<VideoAccount> disconnectVideoAccount(String channel);

  /// Instagram on a new Meta app (unified login): a token pasted from the
  /// app dashboard. Throws [ApiException] `bad_token` when it reaches no account.
  Future<VideoAccount> saveInstagramToken(String token);
}

class FeedPage {
  const FeedPage(this.items, this.next);
  final List<Post> items;

  /// Cursor for the next page, or null at the end.
  final String? next;
}

/// A person found by search.
class PersonHit {
  const PersonHit({required this.id, required this.handle, required this.displayName, this.bio = '', this.photoUrl});

  factory PersonHit.fromJson(Map<String, dynamic> j) => PersonHit(
    id: j['id'] as String,
    handle: j['handle'] as String,
    displayName: j['displayName'] as String,
    bio: j['bio'] as String? ?? '',
    photoUrl: j['photoUrl'] as String?,
  );

  final String id;
  final String handle;
  final String displayName;
  final String bio;
  final String? photoUrl;
}

/// The server asks for a typing check (HTTP 428) before more activity.
bool isHumanCheck(Object e) => e is ApiException && e.status == 428;

class ApiException implements Exception {
  const ApiException(this.status, this.code);
  final int status;
  final String code;

  @override
  String toString() => 'ApiException($status, $code)';
}

/// The writer's calendar day, which is what counts toward writing days.
String localDateOf(DateTime now) =>
    '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
