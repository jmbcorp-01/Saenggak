import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/data/app_state.dart';
import 'package:saenggak/l10n/l10n.dart';
import 'package:saenggak/models/writer_level.dart';
import 'package:saenggak/screens/profile_screen.dart';
import 'package:saenggak/widgets/avatar.dart';

void main() {
  test('a level needs both writing days and posts, as on the server', () {
    expect(writerLevel(0, 0), 1);
    expect(writerLevel(7, 9), 1);
    expect(writerLevel(6, 50), 1);
    expect(writerLevel(7, 10), 2);
    expect(writerLevel(45, 30), 2);
    expect(writerLevel(30, 40), 3);
    expect(writerLevel(100, 150), 4);
    expect(writerLevel(365, 500), 5);
  });

  test('what is left says days and posts, or only the one still missing', () {
    expect(nextLevelText(7, 9), '새싹까지 1편 남았어요');
    expect(nextLevelText(64, 112), '나무까지 36일 · 38편 남았어요');
    expect(nextLevelText(20, 50), '줄기까지 10일 남았어요');
    expect(nextLevelText(400, 600), isNull);
    AppLang.instance.value = 'en';
    addTearDown(() => AppLang.instance.value = 'ko');
    expect(nextLevelText(7, 9), '1 more post to Sprout');
    expect(nextLevelText(20, 50), '10 more days to Stem');
    expect(nextLevelText(64, 112), 'To Tree: days left 36 · posts left 38');
  });

  test('the ring follows the last post: today, this week, or off', () {
    final now = DateTime(2026, 12, 2, 11);
    expect(recentWriting(DateTime(2026, 12, 2, 0, 5), now), RecentWriting.today);
    expect(recentWriting(DateTime(2026, 11, 27, 9), now), RecentWriting.thisWeek);
    expect(recentWriting(DateTime(2026, 11, 20), now), RecentWriting.none);
    expect(recentWriting(null, now), RecentWriting.none);
  });

  test('each mark is the same every time and sits in the middle of the circle', () {
    expect(stableHash('u1'), stableHash('u1'));
    expect(stableHash('u1'), isNot(stableHash('u2')));
    for (final seed in ['u1', 'me', '4b0b1d6e-1f8a-4c4b-9d2a-7a1d2c3e4f50', 'daniel']) {
      for (final level in [null, 1, 2, 3, 5]) {
        final b = BrushMark.of(seed, level).bounds;
        expect(b.center.dx, closeTo(32, .01), reason: '$seed $level');
        expect(b.center.dy, closeTo(33, .01), reason: '$seed $level');
      }
    }
    expect(BrushMark.of('u1', 1).strokes, hasLength(1));
    expect(BrushMark.of('u1', 2).strokes, hasLength(2));
    expect(BrushMark.of('u1', 3).faint, isNotNull);
  });

  testWidgets('the level row on my profile opens the guide with what is left', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState(backend: DemoBackend());
    await state.start();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ProfileScreen(state: state)),
      ),
    );
    await tester.pumpAndSettle();

    // The level card has its own title and red segments; the follow card
    // a people icon and one unbroken bar, so the two never read as one.
    expect(find.text('내 단계: 씨앗 → 새싹'), findsOneWidget);
    expect(find.textContaining('쓴 날 7/7 · 쓴 글 9/10'), findsOneWidget);
    expect(find.byKey(const Key('level-bar')), findsOneWidget);
    expect(find.text('팔로우 열기 · 3일 남았어요'), findsOneWidget);
    expect(find.byKey(const Key('follow-bar')), findsOneWidget);
    await tester.tap(find.byKey(const Key('level-row')));
    await tester.pumpAndSettle();
    expect(find.text('지금 단계'), findsOneWidget);
    expect(find.text('7 / 7'), findsOneWidget);
    expect(find.text('9 / 10'), findsOneWidget);
    expect(find.text('지금'), findsOneWidget);
  });

  testWidgets("someone else's level row describes them, without progress", (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState(backend: DemoBackend());
    await state.start();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileScreen(state: state, userId: 'u-yoonseo-friend'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('100일 동안 150편 넘게 쓴 사람이에요'), findsOneWidget);
    await tester.tap(find.byKey(const Key('level-row')));
    await tester.pumpAndSettle();
    expect(find.text('서하님의 단계'), findsOneWidget);
    expect(find.text('쓴 날'), findsNothing);
  });
}
