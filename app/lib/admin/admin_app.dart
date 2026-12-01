import 'package:material_ui/material_ui.dart';

import '../api/backend.dart';
import '../api/cognito_auth.dart';
import '../l10n/l10n.dart';
import '../screens/auth_screen.dart';
import '../theme/tokens.dart';
import 'connect_return.dart';
import 'console.dart';

enum _Phase { checking, signIn, notAdmin, ready }

/// The admin console's app: sign in, make sure the account is an admin,
/// then the console. Without [auth] (the demo) it goes straight in.
class AdminApp extends StatefulWidget {
  const AdminApp({super.key, required this.backend, this.auth, this.signedIn = false, this.connect});

  final Backend backend;
  final CognitoAuth? auth;

  /// A saved session was restored.
  final bool signedIn;

  /// Back from signing in as a video account; finished once the console opens.
  final ConnectReturn? connect;

  @override
  State<AdminApp> createState() => _AdminAppState();
}

class _AdminAppState extends State<AdminApp> {
  late _Phase _phase = widget.auth == null || widget.signedIn ? _Phase.checking : _Phase.signIn;
  String _handle = '';

  /// Why the last sign-in did not reach the console, shown above the form.
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (_phase == _Phase.checking) _check();
  }

  /// Only people in the admins group get the console; the server checks again on every call.
  Future<void> _check() async {
    setState(() {
      _phase = _Phase.checking;
      _problem = null;
    });
    try {
      final me = await widget.backend.me();
      if (!mounted) return;
      setState(() {
        _handle = me?.handle ?? '';
        _phase = me?.isAdmin == true ? _Phase.ready : _Phase.notAdmin;
      });
    } catch (e) {
      // Back to the form, saying why, instead of a silent loop that looks
      // like the sign-in itself did nothing.
      if (!mounted) return;
      setState(() {
        _phase = widget.auth == null ? _Phase.notAdmin : _Phase.signIn;
        _problem = e is ApiException
            ? t('로그인은 됐지만 계정을 확인하지 못했어요. ({0})', ['${e.status} ${e.code}'])
            : t('로그인은 됐지만 서버에 닿지 못했어요. 잠시 후 다시 해주세요.');
      });
    }
  }

  Future<void> _signOut() async {
    await widget.auth?.signOut();
    if (mounted) setState(() => _phase = widget.auth == null ? _Phase.checking : _Phase.signIn);
    if (widget.auth == null) _check();
  }

  Widget _home() => switch (_phase) {
    _Phase.checking => const Scaffold(body: Center(child: CircularProgressIndicator())),
    _Phase.signIn => _Narrow(
      child: Column(
        children: [
          if (_problem != null)
            Material(
              key: const Key('admin-sign-in-problem'),
              color: SgColors.raised,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Text(_problem!, style: TextStyle(fontSize: 14, color: SgColors.ink)),
              ),
            ),
          Expanded(
            child: AuthScreen(auth: widget.auth!, signUp: false, onSignedIn: _check),
          ),
        ],
      ),
    ),
    _Phase.notAdmin => Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              t('관리자 계정이 아니에요.'),
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: SgColors.ink),
            ),
            const SizedBox(height: 8),
            Text(t('관리자 그룹에 있는 계정으로 로그인해 주세요.'), style: SgText.small),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _signOut, child: Text(t('다른 계정으로 로그인'))),
          ],
        ),
      ),
    ),
    _Phase.ready => AdminConsole(
      backend: widget.backend,
      adminHandle: _handle,
      onSignOut: _signOut,
      connect: widget.connect,
    ),
  };

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: t('생각 관리자'),
    locale: Locale(AppLang.instance.value),
    supportedLocales: [for (final l in supportedLangs) Locale(l)],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: buildTheme(SgColors.palette),
    home: _home(),
  );
}

/// The sign-in screen at phone width in the middle of a wide window.
class _Narrow extends StatelessWidget {
  const _Narrow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: SgColors.band,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        // The sign-in form sizes its margins from the screen width. Give it
        // this box's width instead, or a wide window leaves it no room and
        // the form draws nothing.
        child: LayoutBuilder(
          builder: (context, box) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(size: Size(box.maxWidth, media.size.height)),
              child: child,
            );
          },
        ),
      ),
    ),
  );
}
