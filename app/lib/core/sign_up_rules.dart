import '../l10n/l10n.dart';

/// The rules a new account and profile must meet, checked as the person types
/// so they see what is wrong before anything is sent. The server checks the
/// same rules again (backend/src/rules/signUp.ts); Cognito checks the password.

/// Letters, numbers and _, 3 to 20 of them. Upper case is allowed while typing
/// and saved in lower case.
final handlePattern = RegExp(r'^[a-z0-9_]{3,20}$');

const handleMin = 3;
const handleMax = 20;
const nameMax = 30;
const bioMax = 160;
const passwordMin = 10;

/// Hangul syllables and jamo, including the half-made letters a Korean
/// keyboard shows while a syllable is being typed.
final _hangul = RegExp(r'[ᄀ-ᇿ㄰-㆏ꥠ-꥿가-힯ힰ-퟿]');
final _space = RegExp(r'\s');
final _handleChars = RegExp(r'^[A-Za-z0-9_]*$');
final _email = RegExp(r"^[^\s@]+@[^\s@]+\.[^\s@]+$");

/// What is wrong with [raw] as an @handle, or null when it is fine. An empty
/// value is only reported when [submitting], so the field does not shout at
/// someone who has not typed yet.
String? handleProblem(String raw, {bool submitting = false}) {
  final value = raw.trim();
  if (value.isEmpty) return submitting ? t('아이디를 입력해주세요.') : null;
  if (_hangul.hasMatch(value)) return t('아이디에는 한글을 쓸 수 없어요. 영문, 숫자, _ 만 쓸 수 있어요.');
  if (_space.hasMatch(value)) return t('아이디에는 띄어쓰기를 쓸 수 없어요.');
  if (!_handleChars.hasMatch(value)) return t('아이디에는 영문, 숫자, _ 만 쓸 수 있어요.');
  if (value.length < handleMin) return submitting ? t('아이디는 3자 이상이어야 해요.') : null;
  if (value.length > handleMax) return t('아이디는 20자까지 쓸 수 있어요.');
  return null;
}

/// What is wrong with [raw] as a display name, or null when it is fine.
String? nameProblem(String raw, {bool submitting = false}) {
  final value = raw.trim();
  if (value.isEmpty) return submitting ? t('닉네임을 입력해주세요.') : null;
  if (value.runes.length > nameMax) return t('닉네임은 30자까지 쓸 수 있어요.');
  if (_invisible.hasMatch(value)) return t('닉네임에 눈에 보이지 않는 문자가 들어 있어요. 지우고 다시 써주세요.');
  if (value.startsWith('@') || value.startsWith('＠')) return t('닉네임은 @로 시작할 수 없어요. @는 아이디에만 붙어요.');
  if (!_visibleWord.hasMatch(value)) return t('닉네임에 글자나 숫자를 하나 이상 넣어주세요. 특수문자만으로는 만들 수 없어요.');
  return null;
}

/// Characters that take no space or show as blank: control and format
/// characters (zero-width spaces, direction marks) and the Hangul fillers,
/// but not the joiner that holds emoji like 👨‍👩‍👧 together.
final _invisible = RegExp(r'(?!\u200D)[\p{Cc}\p{Cf}\u115F\u1160\u3164\uFFA0\u2800]', unicode: true);

/// A letter, a number or an emoji: anything more than punctuation and symbols.
// The analyzer does not know this property, but the Dart VM and browsers do.
// ignore: valid_regexps
final _visibleWord = RegExp(r'[\p{L}\p{N}\p{Extended_Pictographic}]', unicode: true);

/// What is wrong with [raw] as an email address, or null when it is fine.
String? emailProblem(String raw, {bool submitting = false}) {
  final value = raw.trim();
  if (value.isEmpty) return submitting ? t('이메일을 입력해주세요.') : null;
  if (!_email.hasMatch(value)) return submitting ? t('이메일 형식을 확인해주세요. 예: name@example.com') : null;
  return null;
}

/// The parts of the password rule that [password] does not meet yet, in the
/// order they are shown.
List<String> passwordMissing(String password) => [
  if (password.length < passwordMin) t('10자 이상'),
  if (!RegExp('[A-Z]').hasMatch(password)) t('영문 대문자'),
  if (!RegExp('[a-z]').hasMatch(password)) t('영문 소문자'),
  if (!RegExp('[0-9]').hasMatch(password)) t('숫자'),
];

/// What is wrong with a new password, or null when it is fine.
String? passwordProblem(String password, {bool submitting = false}) {
  if (password.isEmpty) return submitting ? t('비밀번호를 입력해주세요.') : null;
  final missing = passwordMissing(password);
  if (missing.isEmpty) return null;
  return t('비밀번호 조건이 부족해요: {0}', [missing.join(', ')]);
}

/// Whether the second password matches the first.
String? confirmProblem(String password, String confirm, {bool submitting = false}) {
  if (confirm.isEmpty) return submitting ? t('비밀번호를 한 번 더 입력해주세요.') : null;
  if (confirm != password) return t('비밀번호가 서로 달라요.');
  return null;
}
