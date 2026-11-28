#!/usr/bin/env bash
# Builds the admin console and puts it at build/web/admin, so it ships with
# the web app and is served at /admin. Run after `flutter build web`.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build web --release -t lib/admin_main.dart --base-href /admin/ -o build/admin

out=build/web/admin
rm -rf "$out"
mkdir -p "$out"
cp -r build/admin/. "$out/"
# The site's own pages live at the root; the console needs only the app.
rm -rf "$out/en" "$out"/{auth,child-safety,privacy,support,terms}.html "$out"/{legal.css,firebase-messaging-sw.js,robots.txt}
# Its own title, and kept out of search results.
sed -i.bak \
  -e 's#<title>[^<]*</title>#<title>생각 관리자</title>#' \
  -e 's#<head>#<head>\n  <meta name="robots" content="noindex, nofollow">#' \
  "$out/index.html"
rm -f "$out/index.html.bak"
echo "admin console at $out"
