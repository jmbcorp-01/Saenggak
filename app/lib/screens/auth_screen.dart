import 'package:material_ui/material_ui.dart';

import '../api/cognito_auth.dart';
import '../core/links.dart';
import '../core/sign_up_rules.dart';
import '../l10n/l10n.dart';
import '../theme/tokens.dart';
import '../widgets/field_label.dart';
import '../widgets/social_buttons.dart';
import '../widgets/symbol_mark.dart';
import 'reset_password_screen.dart';

/// Email sign-up (with the emailed code) and sign-in, and Google and Apple
/// once they are set up.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.auth, required this.signUp, required this.onSignedIn});

  final CognitoAuth auth;
  final bool signUp;

  /// Called once a session exists.
  final Future<void> Function() onSignedIn;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _code = TextEditingController();
  late bool _signUp = widget.signUp;
  bool _needsCode = false;
  bool _busy = false;

  /// Set once they press the button, so empty fields are pointed out only then.
  bool _tried = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() step) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await step();
    } on AuthException catch (e) {
      if (e.type == 'Cancelled') {
        // Closed the sign-in window: nothing to say.
      } else if (e.type == 'UserNotConfirmedException') {
        await widget.auth.resendCode(_email.text.trim());
        setState(() => _needsCode = true);
      } else {
        setState(() => _error = e.message);
      }
    } catch (_) {
      setState(() => _error = t('연결이 불안정해요. 잠시 후 다시 해주세요.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Checks the form before anything is sent, and says what is missing.
  bool _formOk() {
    setState(() {
      _tried = true;
      _error = null;
    });
    final email = _email.text.trim();
    if (_needsCode) {
      if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())) {
        setState(() => _error = t('메일로 받은 6자리 숫자를 입력해주세요.'));
        return false;
      }
      return true;
    }
    if (_signUp) {
      return emailProblem(email, submitting: true) == null &&
          passwordProblem(_password.text, submitting: true) == null &&
          confirmProblem(_password.text, _confirm.text, submitting: true) == null;
    }
    if (email.isEmpty || _password.text.isEmpty) {
      setState(() => _error = t('이메일과 비밀번호를 입력해주세요.'));
      return false;
    }
    return true;
  }

  Future<void> _submit() async {
    if (_busy || !_formOk()) return;
    await _go();
  }

  Future<void> _go() => _run(() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (_needsCode) {
      await widget.auth.confirm(email, _code.text.trim());
    } else if (_signUp) {
      await widget.auth.signUp(email, password);
      setState(() => _needsCode = true);
      return;
    }
    await widget.auth.signIn(email, password);
    await widget.onSignedIn();
  });

  Future<void> _social(String provider) => _run(() async {
    await widget.auth.signInWith(provider);
    await widget.onSignedIn();
  });

  @override
  Widget build(BuildContext context) {
    final social = widget.auth.config.socialProviders;
    final title = _needsCode ? t('이메일을 확인해주세요') : (_signUp ? t('계정 만들기') : t('로그인'));
    final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(25));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SgColors.surface,
        surfaceTintColor: Colors.transparent,
        title: const SymbolMark(size: 28),
        centerTitle: true,
      ),
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: formPadding(context),
          children: [
            Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.5)),
            const SizedBox(height: 8),
            Text(
              _needsCode
                  ? t('{0}로 보낸 6자리 코드를 입력해주세요.', [_email.text.trim()])
                  : social.isNotEmpty
                  ? (_signUp ? t('편한 방법으로 시작해요.') : t('편한 방법으로 들어가요.'))
                  : (_signUp ? t('이메일과 비밀번호로 시작해요.') : t('이메일과 비밀번호로 들어가요.')),
              style: TextStyle(fontSize: 15, color: SgColors.muted),
            ),
            const SizedBox(height: 28),
            if (!_needsCode && social.isNotEmpty) SocialButtons(providers: social, busy: _busy, onPressed: _social),
            if (!_needsCode && _signUp) ...[const RequiredNote(), const SizedBox(height: 12)],
            if (!_needsCode) ...[
              TextField(
                key: const Key('email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                onChanged: (_) => setState(() {}),
                decoration: _field(
                  _signUp ? null : t('이메일'),
                  label: _signUp ? fieldLabel(t('이메일')) : null,
                  error: _signUp ? emailProblem(_email.text, submitting: _tried) : null,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('password'),
                controller: _password,
                obscureText: true,
                autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
                onChanged: (_) => setState(() {}),
                decoration: _field(
                  _signUp ? null : t('비밀번호'),
                  label: _signUp ? fieldLabel(t('비밀번호')) : null,
                  helper: _signUp ? t('10자 이상, 영문 대문자·소문자·숫자를 섞어 주세요.') : null,
                  error: _signUp ? passwordProblem(_password.text, submitting: _tried) : null,
                ),
                textInputAction: _signUp ? TextInputAction.next : TextInputAction.done,
                onSubmitted: _signUp ? null : (_) => _submit(),
              ),
              if (_signUp) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('password-confirm'),
                  controller: _confirm,
                  obscureText: true,
                  autofillHints: const [AutofillHints.newPassword],
                  onChanged: (_) => setState(() {}),
                  decoration: _field(
                    null,
                    label: fieldLabel(t('비밀번호 확인')),
                    error: confirmProblem(_password.text, _confirm.text, submitting: _tried),
                  ),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ] else
              TextField(
                key: const Key('code'),
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: _field(t('인증 코드')),
                onSubmitted: (_) => _submit(),
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: TextStyle(fontSize: 14, color: SgColors.accentText)),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('auth-submit'),
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: SgColors.ink,
                foregroundColor: SgColors.onInk,
                minimumSize: const Size.fromHeight(50),
                shape: pill,
                textStyle: SgText.label(size: 16, weight: FontWeight.w700),
              ),
              child: _busy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: SgColors.onInk),
                    )
                  : Text(_needsCode ? t('인증하기') : (_signUp ? t('다음') : t('로그인'))),
            ),
            if (_signUp && !_needsCode)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(t('가입하면 '), style: SgText.small),
                    InkWell(
                      onTap: () => openPage('terms.html'),
                      child: Text(t('이용약관'), style: TextStyle(fontSize: 13, decoration: TextDecoration.underline)),
                    ),
                    Text(t('과 '), style: SgText.small),
                    InkWell(
                      onTap: () => openPage('privacy.html'),
                      child: Text(t('개인정보 처리방침'), style: TextStyle(fontSize: 13, decoration: TextDecoration.underline)),
                    ),
                    Text(t('에 동의하게 돼요. 만 14세 이상만 가입할 수 있어요.'), style: SgText.small),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            if (_needsCode)
              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        final messenger = ScaffoldMessenger.maybeOf(context);
                        _run(() async {
                          await widget.auth.resendCode(_email.text.trim());
                          messenger?.showSnackBar(SnackBar(content: Text(t('새 코드를 보냈어요.'))));
                        });
                      },
                style: TextButton.styleFrom(foregroundColor: SgColors.muted),
                child: Text(t('코드 다시 받기')),
              )
            else
              TextButton(
                onPressed: () => setState(() {
                  _signUp = !_signUp;
                  _tried = false;
                  _error = null;
                }),
                style: TextButton.styleFrom(foregroundColor: SgColors.accentText),
                child: Text(_signUp ? t('이미 계정이 있어요') : t('새 계정 만들기')),
              ),
            if (!_needsCode && !_signUp)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ResetPasswordScreen(auth: widget.auth, email: _email.text.trim()),
                        ),
                      ),
                style: TextButton.styleFrom(foregroundColor: SgColors.muted),
                child: Text(t('비밀번호를 잊었어요')),
              ),
          ],
        ),
      ),
    );
  }

  InputDecoration _field(String? text, {Widget? label, String? helper, String? error}) => InputDecoration(
    labelText: text,
    label: label,
    helperText: helper,
    helperMaxLines: 2,
    errorText: error,
    errorMaxLines: 2,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    // Muted, not outline: the box's edge must stand out 3:1 (WCAG 1.4.11).
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: SgColors.muted),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: SgColors.ink, width: 1.5),
    ),
  );
}
