import 'package:http/http.dart' as http;

import 'native_client_stub.dart' if (dart.library.io) 'native_client_io.dart' as impl;

/// The HTTP client the app talks to the server with.
///
/// On iPhone and Android this is the phone's own network stack (URLSession,
/// Cronet) rather than Dart's socket client, so connections get what the
/// system offers, including post-quantum (ML-KEM) key exchange on iOS 26 and
/// current Android. Elsewhere, including the web and tests, it is the plain
/// package:http client; browsers already negotiate post-quantum TLS themselves.
http.Client platformHttpClient() => impl.platformHttpClient();
