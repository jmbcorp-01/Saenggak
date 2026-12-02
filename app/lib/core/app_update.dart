import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/backend.dart';
import '../models/app_version.dart';

/// Where to send someone when the server has no store link.
const iosStoreUrl = 'https://apps.apple.com/app/id6839521849';
const androidStoreUrl = 'https://play.google.com/store/apps/details?id=app.saenggak';

class UpdateState {
  const UpdateState({this.need = UpdateNeed.none, this.latest = '', this.storeUrl = '', this.ios = true});

  final UpdateNeed need;
  final String latest;
  final String storeUrl;

  /// For the button's words: App Store or Google Play.
  final bool ios;
}

/// Whether this app is behind the versions the console set. Checked at start
/// and when the app comes back, at most every half hour; only on phones,
/// since the web app is always the latest.
class AppUpdate extends ValueNotifier<UpdateState> {
  AppUpdate._() : super(const UpdateState());

  static final instance = AppUpdate._();
  static const _storage = FlutterSecureStorage();
  static const _key = 'update_dismissed';

  DateTime? _checkedAt;

  /// The version whose card was closed, so it stays closed for that version.
  final dismissed = ValueNotifier<String?>(null);

  /// [current] and [platform] are for tests; the app reads its own.
  Future<void> check(Backend backend, {String? current, TargetPlatform? platform, DateTime? now}) async {
    final at = now ?? DateTime.now();
    if (_checkedAt != null && at.difference(_checkedAt!) < const Duration(minutes: 30)) return;
    final target = platform ?? (kIsWeb ? null : defaultTargetPlatform);
    final ios = target == TargetPlatform.iOS;
    if (!ios && target != TargetPlatform.android) return;
    _checkedAt = at;
    try {
      final version = current ?? (await PackageInfo.fromPlatform()).version;
      final versions = await backend.appVersions();
      if (versions == null) return;
      dismissed.value ??= await _storage.read(key: _key).catchError((_) => null);
      final rule = ios ? versions.ios : versions.android;
      value = UpdateState(
        need: updateNeed(version, rule),
        latest: rule.latest,
        storeUrl: rule.url ?? (ios ? iosStoreUrl : androidStoreUrl),
        ios: ios,
      );
    } catch (_) {
      // Without an answer the app carries on as it is.
    }
  }

  /// The feed card shows for a newer version that was not closed.
  bool get showCard => value.need == UpdateNeed.available && dismissed.value != value.latest;

  void dismiss() {
    dismissed.value = value.latest;
    _storage.write(key: _key, value: value.latest).catchError((_) {});
  }

  Future<void> openStore() async {
    final url = value.storeUrl;
    if (url.isEmpty) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @visibleForTesting
  void reset() {
    _checkedAt = null;
    dismissed.value = null;
    value = const UpdateState();
  }
}
