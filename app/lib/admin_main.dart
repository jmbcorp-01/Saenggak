import 'package:material_ui/material_ui.dart';

import 'admin/admin_app.dart';
import 'admin/connect_return.dart';
import 'api/cognito_auth.dart';
import 'api/config.dart';
import 'api/demo_backend.dart';
import 'api/http_backend.dart';
import 'api/token_store.dart';
import 'core/appearance.dart';
import 'l10n/l10n.dart';

/// The admin console, built on its own and served at /admin. It shares the
/// web app's settings (config.json) and sign-in, not its screens.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Appearance.instance.load();
  await AppLang.instance.load();
  final config = await ApiConfig.load();
  // Back from signing in as a YouTube or TikTok account.
  final connect = ConnectReturn.from(Uri.base);
  if (config.isDemo) {
    runApp(AdminApp(backend: DemoBackend(), connect: connect));
    return;
  }
  final auth = CognitoAuth(config, store: const SecureTokenStore());
  final signedIn = await auth.restore();
  runApp(
    AdminApp(
      backend: HttpBackend(baseUrl: config.apiUrl, auth: auth),
      auth: auth,
      signedIn: signedIn,
      connect: connect,
    ),
  );
}
