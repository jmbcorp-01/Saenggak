import '../models/video.dart';

/// What Google or TikTok sent back after an admin signed in as one of
/// Saenggak's video accounts: the browser lands on
/// /admin/connect/{channel}?code=…&state=… (or ?error=… when they said no).
class ConnectReturn {
  const ConnectReturn({required this.channel, this.code, this.state, this.error});

  final String channel;
  final String? code;
  final String? state;
  final String? error;

  /// The return in [uri], or null when it is not one.
  static ConnectReturn? from(Uri uri) {
    final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final i = seg.indexOf('connect');
    if (i < 1 || seg[i - 1] != 'admin' || i + 1 >= seg.length) return null;
    final channel = seg[i + 1];
    if (!videoAccountChannels.contains(channel)) return null;
    final q = uri.queryParameters;
    final code = q['code'];
    final state = q['state'];
    final error = q['error'] ?? q['error_description'];
    if ((code == null || state == null) && error == null) return null;
    return ConnectReturn(channel: channel, code: code, state: state, error: error);
  }
}
