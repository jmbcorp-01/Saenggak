import 'replace_url_io.dart' if (dart.library.js_interop) 'replace_url_web.dart' as impl;

/// Changes the address in the browser's bar without loading a page, so a
/// reload does not repeat what the old address asked for. Does nothing
/// outside the web.
void replaceUrl(String path) => impl.replaceUrl(path);
