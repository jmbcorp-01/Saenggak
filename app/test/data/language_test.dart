import 'package:flutter_test/flutter_test.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/data/app_state.dart';
import 'package:saenggak/l10n/l10n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppLang.instance.value = 'ko';
    AppLang.instance.chosen = false;
  });

  Future<AppState> signedInWithAccountLanguage(String locale) async {
    final backend = DemoBackend();
    final me = (await backend.me())!;
    await backend.saveProfile(
      handle: me.handle,
      displayName: me.displayName,
      bio: me.bio,
      locale: locale,
      timeZone: me.timeZone,
    );
    return AppState(backend: backend);
  }

  test('a language chosen on this device survives a launch, and the account follows it', () async {
    final state = await signedInWithAccountLanguage('en');
    AppLang.instance.value = 'ko';
    AppLang.instance.chosen = true;

    await state.loadMe();
    await Future<void>.delayed(Duration.zero);

    expect(AppLang.instance.value, 'ko');
    expect(state.me!.locale, 'ko');
    expect((await state.backend.me())!.locale, 'ko');
  });

  test('a device with no choice of its own takes the account language', () async {
    final state = await signedInWithAccountLanguage('en');
    AppLang.instance.value = 'ko';
    AppLang.instance.chosen = false;

    await state.loadMe();

    expect(AppLang.instance.value, 'en');
    expect(state.me!.locale, 'en');
  });
}
