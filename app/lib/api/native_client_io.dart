import 'dart:io';

import 'package:cronet_http/cronet_http.dart';
import 'package:cupertino_http/cupertino_http.dart';
import 'package:http/http.dart' as http;

http.Client platformHttpClient() {
  if (Platform.isIOS) return CupertinoClient.defaultSessionConfiguration();
  if (Platform.isAndroid) {
    try {
      return CronetClient.fromCronetEngine(CronetEngine.build(cacheMode: CacheMode.disabled), closeEngine: true);
    } catch (_) {
      // No Google Play Services (so no Cronet) on this phone: fall back to Dart's client.
    }
  }
  return http.Client();
}
