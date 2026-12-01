import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/cognito_auth.dart';
import 'package:saenggak/api/config.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/core/sign_up_rules.dart';
import 'package:saenggak/data/app_state.dart';
import 'package:saenggak/l10n/l10n.dart';
import 'package:saenggak/screens/auth_screen.dart';
import 'package:saenggak/screens/profile_setup_screen.dart';

void main() {
  tearDown(() => AppLang.instance.value = 'ko');

  group('handle', () {
    test('Korean, spaces and symbols are named as soon as they are typed', () {
      expect(handleProblem('한글'), contains('한글'));
      expect(handleProblem('abcㅎ'), contains('한글'));
      expect(handleProblem('ab cd'), contains('띄어쓰기'));
      expect(handleProblem('ab-cd'), '아이디에는 영문, 숫자, _ 만 쓸 수 있어요.');
      expect(handleProblem('é_ok'), '아이디에는 영문, 숫자, _ 만 쓸 수 있어요.');
    });

    test('too short and empty wait until they press save', () {
      expect(handleProblem(''), isNull);
      expect(handleProblem('ab'), isNull);
      expect(handleProblem('', submitting: true), '아이디를 입력해주세요.');
      expect(handleProblem('ab', submitting: true), '아이디는 3자 이상이어야 해요.');
      expect(handleProblem('a' * 21), '아이디는 20자까지 쓸 수 있어요.');
    });

    test('letters, numbers and _ are fine, capitals too', () {
      for (final ok in ['abc', 'Jin_ho', 'a1_', 'a' * 20]) {
        expect(handleProblem(ok, submitting: true), isNull, reason: ok);
      }
    });

    test('the warning is in English too', () {
      AppLang.instance.value = 'en';
      expect(handleProblem('한글'), "Usernames can't contain Korean. Use only English letters, numbers or _.");
    });
  });

  test('password lists what is still missing', () {
    expect(passwordProblem(''), isNull);
    expect(passwordProblem('', submitting: true), '비밀번호를 입력해주세요.');
    expect(passwordProblem('abc'), '비밀번호 조건이 부족해요: 10자 이상, 영문 대문자, 숫자');
    expect(passwordProblem('Abcdefghi1'), isNull);
    expect(confirmProblem('Abcdefghi1', 'Abcdefghi2'), '비밀번호가 서로 달라요.');
    expect(confirmProblem('Abcdefghi1', '', submitting: true), '비밀번호를 한 번 더 입력해주세요.');
  });

  test('name: invisible characters, a leading @ and only symbols are refused', () {
    expect(nameProblem('a\u200Bb'), contains('보이지 않는'));
    expect(nameProblem('\u3164\u3164'), contains('보이지 않는'));
    expect(nameProblem('@admin'), contains('@'));
    expect(nameProblem('!!!!'), contains('특수문자만'));
    expect(nameProblem('★☆'), contains('특수문자만'));
    for (final ok in ['★지노★', 'Jin!', '👨\u200D👩\u200D👧', '🌙', 'a@b', '새사람']) {
      expect(nameProblem(ok, submitting: true), isNull, reason: ok);
    }
    AppLang.instance.value = 'en';
    expect(nameProblem('@admin'), "Names can't start with @. Only usernames have an @.");
  });

  test('email', () {
    expect(emailProblem('', submitting: true), '이메일을 입력해주세요.');
    expect(emailProblem('me@', submitting: true), startsWith('이메일 형식을'));
    expect(emailProblem(' me@example.com ', submitting: true), isNull);
  });

  testWidgets('sign-up marks required fields and sends nothing until the form is right', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreen(
          auth: CognitoAuth(const ApiConfig(apiUrl: 'x', region: 'r', clientId: 'c')),
          signUp: true,
          onSignedIn: () async {},
        ),
      ),
    );
    expect(find.text('* 표시는 꼭 입력해야 하는 항목이에요.', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('password-confirm')), findsOneWidget);

    await tester.tap(find.byKey(const Key('auth-submit')));
    await tester.pump();
    expect(find.text('이메일을 입력해주세요.'), findsOneWidget);
    expect(find.text('비밀번호를 입력해주세요.'), findsOneWidget);
    expect(find.text('비밀번호를 한 번 더 입력해주세요.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('email')), 'me@example.com');
    await tester.enterText(find.byKey(const Key('password')), 'Abcdefghi1');
    await tester.enterText(find.byKey(const Key('password-confirm')), 'Abcdefghi9');
    await tester.pump();
    expect(find.text('비밀번호가 서로 달라요.'), findsOneWidget);
    expect(find.text('이메일을 입력해주세요.'), findsNothing);
  });

  testWidgets('profile setup warns about Korean in the username and does not save', (tester) async {
    final state = AppState(backend: DemoBackend(), deviceTimeZone: () async => 'Asia/Seoul');
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileSetupScreen(state: state, firstTime: true, onDone: () => done = true),
      ),
    );
    await tester.enterText(find.byKey(const Key('name')), '새사람');
    await tester.enterText(find.byKey(const Key('handle')), '새사람');
    await tester.pump();
    expect(find.text('아이디에는 한글을 쓸 수 없어요. 영문, 숫자, _ 만 쓸 수 있어요.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-save')));
    await tester.pumpAndSettle();
    expect(done, isFalse);

    await tester.enterText(find.byKey(const Key('handle')), 'New_Person');
    await tester.pumpAndSettle();
    expect(find.textContaining('한글을 쓸 수 없어요'), findsNothing);
    await tester.tap(find.byKey(const Key('profile-save')));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(state.me?.handle, 'new_person');
  });
}
