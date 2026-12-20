import 'package:web/web.dart' as web;

void setPageLang(String lang) => web.document.documentElement?.setAttribute('lang', lang);
