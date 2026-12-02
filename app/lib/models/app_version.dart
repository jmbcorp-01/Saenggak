/// The app versions the console sets for one store. Empty means no rule; the
/// server has the same rules (backend/src/rules/appVersion.ts).
class StoreVersions {
  const StoreVersions({this.latest = '', this.required = '', this.url});

  /// Below this the feed shows "새 버전이 있어요", once per version.
  final String latest;

  /// Below this the app shows only the update screen.
  final String required;

  /// The store page, or null when the server has none.
  final String? url;

  factory StoreVersions.fromJson(Map<String, dynamic>? j) => StoreVersions(
    latest: j?['latest'] as String? ?? '',
    required: j?['required'] as String? ?? '',
    url: j?['url'] as String?,
  );

  Map<String, dynamic> toJson() => {'latest': latest, 'required': required};
}

class AppVersions {
  const AppVersions({this.ios = const StoreVersions(), this.android = const StoreVersions()});

  final StoreVersions ios;
  final StoreVersions android;

  factory AppVersions.fromJson(Map<String, dynamic> j) => AppVersions(
    ios: StoreVersions.fromJson(j['ios'] as Map<String, dynamic>?),
    android: StoreVersions.fromJson(j['android'] as Map<String, dynamic>?),
  );

  Map<String, dynamic> toJson() => {'ios': ios.toJson(), 'android': android.toJson()};
}

final _version = RegExp(r'^\d{1,4}(\.\d{1,4}){0,2}$');

/// "1.0.4" and the like, or empty for no rule.
bool isVersion(String v) => v.isEmpty || _version.hasMatch(v);

/// Negative when [a] is older than [b], by number, so 1.0.10 is newer than 1.0.9.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [for (final p in v.split('.')) int.tryParse(p) ?? 0];
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < pa.length ? pa[i] : 0) - (i < pb.length ? pb[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

enum UpdateNeed { none, available, required }

/// What the app at [current] should show for its store's [rule].
UpdateNeed updateNeed(String current, StoreVersions rule) {
  if (current.isEmpty || !isVersion(current)) return UpdateNeed.none;
  if (rule.required.isNotEmpty && compareVersions(current, rule.required) < 0) return UpdateNeed.required;
  if (rule.latest.isNotEmpty && compareVersions(current, rule.latest) < 0) return UpdateNeed.available;
  return UpdateNeed.none;
}
