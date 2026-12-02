import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/core/app_update.dart';
import 'package:saenggak/data/app_state.dart';
import 'package:saenggak/main.dart';
import 'package:saenggak/models/app_version.dart';

import '../admin/console_test.dart' show openConsole;

const rule = AppVersions(
  ios: StoreVersions(latest: '1.0.4', required: '1.0.2', url: 'https://apps.apple.com/app/id1'),
  android: StoreVersions(latest: '1.0.4'),
);

void main() {
  setUp(AppUpdate.instance.reset);

  test('versions compare by number, and empty means no rule', () {
    expect(compareVersions('1.0.10', '1.0.9'), greaterThan(0));
    expect(compareVersions('1.0', '1.0.0'), 0);
    expect(updateNeed('1.0.3', rule.ios), UpdateNeed.available);
    expect(updateNeed('1.0.1', rule.ios), UpdateNeed.required);
    expect(updateNeed('1.0.4', rule.ios), UpdateNeed.none);
    expect(updateNeed('1.0.1', const StoreVersions()), UpdateNeed.none);
    expect(isVersion('1.0.4'), isTrue);
    expect(isVersion('v1'), isFalse);
  });

  test('each phone follows its own store, and the web never asks', () async {
    final backend = DemoBackend()..demoVersions = rule;
    await AppUpdate.instance.check(backend, current: '1.0.1', platform: TargetPlatform.android);
    expect(AppUpdate.instance.value.need, UpdateNeed.available);
    expect(AppUpdate.instance.value.storeUrl, androidStoreUrl);

    AppUpdate.instance.reset();
    await AppUpdate.instance.check(backend, current: '1.0.1', platform: TargetPlatform.iOS);
    expect(AppUpdate.instance.value.need, UpdateNeed.required);
    expect(AppUpdate.instance.value.storeUrl, 'https://apps.apple.com/app/id1');

    AppUpdate.instance.reset();
    await AppUpdate.instance.check(backend, current: '1.0.1', platform: TargetPlatform.linux);
    expect(AppUpdate.instance.value.need, UpdateNeed.none);
  });

  testWidgets('a newer version shows a card on the feed until it is closed', (tester) async {
    final backend = DemoBackend()..demoVersions = rule;
    // Storage answers outside the test's fake clock.
    await tester.runAsync(() => AppUpdate.instance.check(backend, current: '1.0.3', platform: TargetPlatform.iOS));
    await tester.pumpWidget(SaenggakApp(state: AppState(backend: backend)));
    await tester.tap(find.text('로그인'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('update-card')), findsOneWidget);
    expect(find.text('새 버전이 있어요'), findsOneWidget);
    expect(find.text('1.0.4 버전이 나왔어요'), findsOneWidget);

    await tester.tap(find.byKey(const Key('update-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('update-card')), findsNothing);
    expect(AppUpdate.instance.dismissed.value, '1.0.4');
  });

  testWidgets('below the required version only the update screen shows', (tester) async {
    final backend = DemoBackend()..demoVersions = rule;
    // Storage answers outside the test's fake clock.
    await tester.runAsync(() => AppUpdate.instance.check(backend, current: '1.0.1', platform: TargetPlatform.iOS));
    await tester.pumpWidget(SaenggakApp(state: AppState(backend: backend)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('update-required')), findsOneWidget);
    expect(find.text('업데이트가 필요해요'), findsOneWidget);
    expect(find.text('App Store에서 업데이트'), findsOneWidget);
    expect(find.text('로그인'), findsNothing);
  });

  testWidgets('the console sets each store\'s versions and refuses a required one above the latest', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await tester.tap(find.byKey(const Key('app-version')));
    await tester.pumpAndSettle();
    expect(find.text('iPhone (App Store)'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ios-latest')), '1.0.4');
    await tester.enterText(find.byKey(const Key('ios-required')), '1.1.0');
    await tester.tap(find.byKey(const Key('app-version-save')));
    await tester.pumpAndSettle();
    expect(find.text('꼭 필요한 버전은 최신 버전보다 높을 수 없어요.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ios-required')), '1.0.0');
    await tester.enterText(find.byKey(const Key('android-latest')), '1.0.4');
    await tester.tap(find.byKey(const Key('app-version-save')));
    await tester.pumpAndSettle();
    expect(backend.demoVersions.ios.latest, '1.0.4');
    expect(backend.demoVersions.ios.required, '1.0.0');
    expect(backend.demoVersions.android.latest, '1.0.4');
    expect(backend.demoVersions.android.required, '');
  });
}
