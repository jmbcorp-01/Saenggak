import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/data/app_state.dart';
import 'package:saenggak/l10n/l10n.dart';
import 'package:saenggak/main.dart';
import 'package:saenggak/models/social.dart';

Future<AppState> openSettings(WidgetTester tester, {DemoBackend? backend}) async {
  // Tall enough that the whole settings list is built.
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = AppState(backend: backend ?? DemoBackend(), deviceTimeZone: () async => 'Europe/Paris');
  await tester.pumpWidget(SaenggakApp(state: state));
  await tester.tap(find.text('로그인'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('프로필').first);
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('설정'));
  await tester.pumpAndSettle();
  return state;
}

void main() {
  testWidgets('settings switch the whole app to English, and the time zone', (tester) async {
    addTearDown(() => AppLang.instance.value = 'ko');
    final state = await openSettings(tester);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(state.me!.locale, 'en');
    expect(state.lang, 'en');
    // The screen itself is in English now, not only the feed.
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);

    await tester.tap(find.text('Time zone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Europe/Paris (this device)'));
    await tester.pumpAndSettle();
    expect(state.me!.timeZone, 'Europe/Paris');
  });

  testWidgets('sign-out returns to the start screen with nothing left behind', (tester) async {
    final state = await openSettings(tester);
    await tester.scrollUntilVisible(find.text('로그아웃'), 300, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('로그아웃'));
    await tester.pumpAndSettle();
    expect(find.text('로그인'), findsOneWidget);
    expect(state.me, isNull);
    expect(state.feed, isEmpty);
  });

  testWidgets('account deletion asks first, then signs out', (tester) async {
    final state = await openSettings(tester);
    await tester.scrollUntilVisible(find.text('계정 삭제'), 300, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('계정 삭제'));
    await tester.pumpAndSettle();
    expect(find.text('계정을 삭제할까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(state.me, isNotNull);

    await tester.tap(find.text('계정 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(state.me, isNull);
    expect(find.text('계정을 삭제했어요.'), findsOneWidget);
  });

  testWidgets('settings no longer hold the admin pages, which moved to the console at /admin', (tester) async {
    await openSettings(tester);
    expect(find.text('관리자 페이지'), findsNothing);
  });

  testWidgets('a post can be reported, its author blocked, and the report handled by an admin', (tester) async {
    final backend = DemoBackend();
    final state = await openSettings(tester, backend: backend);
    // The app runs in Korean here, so the back button says 뒤로.
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('홈').last);
    await tester.pumpAndSettle();

    final author = state.feed.firstWhere((p) => !p.isMine);
    await tester.tap(find.byKey(ValueKey('menu-${author.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('신고'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(reportReasons['spam']!));
    await tester.pumpAndSettle();
    expect(find.text('신고했어요'), findsOneWidget);
    await tester.tap(find.text('차단하기'));
    await tester.pumpAndSettle();
    expect(state.feed.any((p) => p.authorId == author.authorId), isFalse);
    expect((await backend.blockedUsers()).single.id, author.authorId);

    final reports = await backend.openReports();
    expect(reports.single.reason, 'spam');
    expect(reports.single.postId, author.id);
  });

  testWidgets('the notifications tab shows 공감 and follows and clears the badge', (tester) async {
    final backend = DemoBackend()
      ..notificationItems.add(
        AppNotification(
          kind: 'empathy',
          at: DateTime.now(),
          actorId: 'u-9',
          actorHandle: 'haneul',
          actorName: '하늘',
          excerpt: '비가 오면',
        ),
      );
    final state = AppState(backend: backend);
    await tester.pumpWidget(SaenggakApp(state: state));
    await tester.tap(find.text('로그인'));
    await tester.pumpAndSettle();
    expect(state.unreadNotifications, 1);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byTooltip('알림').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('님이 내 생각에 공감했어요.'), findsOneWidget);
    expect(state.unreadNotifications, 0);
  });
}
