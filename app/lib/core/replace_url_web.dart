import 'package:web/web.dart' as web;

void replaceUrl(String path) => web.window.history.replaceState(null, '', path);
