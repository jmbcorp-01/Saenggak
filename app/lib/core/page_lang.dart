import 'page_lang_io.dart' if (dart.library.js_interop) 'page_lang_web.dart' as impl;

/// Tells the browser which language the page is in, so screen readers read
/// it with the right voice. Does nothing outside the web.
void setPageLang(String lang) => impl.setPageLang(lang);
