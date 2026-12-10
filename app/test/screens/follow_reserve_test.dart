import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/data/app_state.dart';
import 'package:saenggak/main.dart';
import 'package:saenggak/models/profile.dart';
import 'package:saenggak/models/social.dart';
import 'package:saenggak/screens/profile_screen.dart';

Future<void> openHaru(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SaenggakApp(state: state));
  await tester.tap(find.text('로그인'));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining('@haru', findRichText: true).first);
  await tester.pumpAndSettle();
}

const unlockedMe = Profile(id: 'me', handle: 'me', displayName: '나', writingDays: 12, followUnlocked: true, isMe: true);

void main() {
  testWidgets('a reader short of 10 days reserves, sees it kept, and can cancel', (tester) async {
    final state = AppState(backend: DemoBackend());
    await openHaru(tester, state);
    expect(find.textContaining('내가 3일 더 쓰면 팔로우가 열려요'), findsOneWidget);

    await tester.tap(find.byKey(const Key('follow')));
    await tester.pumpAndSettle();
    expect(find.text('하루 님을 팔로우 예약할까요?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reserve-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('하루 님을 예약했어요. 내가 3일 더 쓰면 바로 이어져요.'), findsOneWidget);
    expect(find.text('예약했어요'), findsOneWidget);
    expect(find.textContaining('예약해 두었어요.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('follow')));
    await tester.pumpAndSettle();
    expect(find.text('팔로우 예약을 취소했어요.'), findsOneWidget);
    expect(find.text('팔로우 예약 · 3일 남음'), findsOneWidget);
  });

  testWidgets('closing the sheet reserves nothing', (tester) async {
    final state = AppState(backend: DemoBackend());
    await openHaru(tester, state);
    await tester.tap(find.byKey(const Key('follow')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(find.text('팔로우 예약 · 3일 남음'), findsOneWidget);
  });

  testWidgets('a writer short of 10 days shows how far along they are', (tester) async {
    final backend = DemoBackend(me: unlockedMe)..writerDays['u-haru'] = 7;
    final state = AppState(backend: backend);
    await openHaru(tester, state);
    expect(find.text('하루 님은 아직 쓴 날이 7일이에요. 10일이 되면 바로 이어져요.'), findsOneWidget);
    expect(find.text('7/10'), findsOneWidget);
    expect(find.text('팔로우 예약'), findsOneWidget);

    await tester.tap(find.byKey(const Key('follow')));
    await tester.pumpAndSettle();
    expect(find.textContaining('하루 님이 3일 더 쓰면 자동으로 팔로우되고'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reserve-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('하루 님을 예약했어요. 10일이 되면 바로 이어져요.'), findsOneWidget);
    expect(find.text('예약해 두었어요. 하루 님이 3일 더 쓰면 자동으로 팔로우돼요.'), findsOneWidget);
  });

  testWidgets('once both have 10 days the button simply follows', (tester) async {
    final state = AppState(backend: DemoBackend(me: unlockedMe));
    await openHaru(tester, state);
    expect(find.byKey(const Key('follow-why')), findsNothing);
    await tester.tap(find.byKey(const Key('follow')));
    await tester.pumpAndSettle();
    expect(find.text('팔로잉'), findsWidgets);
  });

  testWidgets('my follow card shows how many people wait, to me only', (tester) async {
    const me = Profile(id: 'me', handle: 'me', displayName: '나', writingDays: 7, isMe: true, waitingCount: 3);
    final state = AppState(backend: DemoBackend(me: me));
    await state.start();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ProfileScreen(state: state))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('waiting-count')), findsOneWidget);
    expect(find.text('3명이 내 팔로우를 기다리고 있어요'), findsOneWidget);
  });

  testWidgets('notifications say when a reservation went through, on both sides', (tester) async {
    final now = DateTime.now();
    final backend = DemoBackend()
      ..notificationItems.addAll([
        AppNotification(kind: 'reserved', at: now, actorId: 'u-daniel', actorHandle: 'daniel', actorName: 'Daniel'),
        AppNotification(kind: 'joined', at: now, actorId: 'u-haru', actorHandle: 'haru', actorName: '하루'),
      ]);
    final state = AppState(backend: backend);
    await tester.pumpWidget(SaenggakApp(state: state));
    await tester.tap(find.text('로그인'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('알림').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('님이 기다리던 팔로우가 이어졌어요.', findRichText: true), findsOneWidget);
    expect(find.textContaining('님과 이어졌어요. 예약해 둔 팔로우가 시작됐어요.', findRichText: true), findsOneWidget);
  });
}
