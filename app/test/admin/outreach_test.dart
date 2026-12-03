import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/models/outreach.dart';

import 'console_test.dart' show go, openConsole;

void main() {
  test('works out the next goal and the days to it', () {
    const g = GoalProgress(users: 42, signups14: 28);
    expect(g.next, 100);
    expect(g.pace, 2);
    expect(g.daysToNext, 29);
    expect(const GoalProgress(users: 12000).next, isNull);
    expect(const GoalProgress(users: 3).daysToNext, isNull);
  });

  testWidgets('the goals page shows how far along, and what to do now', (tester) async {
    final backend = DemoBackend()..demoUsers = 42;
    await openConsole(tester, backend);
    await go(tester, 'goals');
    expect(find.text('42명'), findsOneWidget);
    expect(find.text('다음 목표 100명까지 58명 남았어요.'), findsOneWidget);
    expect(find.text('100명까지 할 일'), findsOneWidget);
    expect(find.text('카페와 커뮤니티의 홍보 게시판에 소개 글 올리기 (하루 2~3곳)'), findsOneWidget);
    expect(find.text('진행 중'), findsOneWidget);
    await tester.tap(find.byKey(const Key('goal-to-targets')));
    await tester.pumpAndSettle();
    expect(find.text('생각을 쓸 만한 사람들의 묶음과, 그들이 모이는 곳'), findsOneWidget);
  });

  testWidgets('takes Claude’s suggested groups and puts one to use', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'targets');
    expect(find.text('20대 필사러'), findsWidgets);
    await tester.tap(find.byKey(const Key('persona-suggest')));
    await tester.pumpAndSettle();
    expect(find.text('추천 (검토 필요) 4'), findsOneWidget);
    await tester.tap(find.byKey(const Key('persona-use-ps-2')));
    await tester.pumpAndSettle();
    expect(find.text('활성 2'), findsOneWidget);
    expect((await backend.personas()).firstWhere((p) => p.id == 'ps-2').status, 'active');
  });

  testWidgets('finds places for a group, adds one by hand and marks it', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'targets');
    expect(find.text('#필사스타그램'), findsOneWidget);
    expect(find.text('Claude 제안 · 직접 확인 필요'), findsOneWidget);
    await tester.tap(find.byKey(const Key('places-find')));
    await tester.pumpAndSettle();
    expect(find.text('#오늘의문장'), findsOneWidget);

    await tester.tap(find.byKey(const Key('places-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('place-name')), '필사 모임 카페');
    await tester.tap(find.byKey(const Key('place-save')));
    await tester.pumpAndSettle();
    expect(find.text('필사 모임 카페'), findsOneWidget);

    final added = (await backend.personaPlaces('ps-1')).places.firstWhere((p) => p.name == '필사 모임 카페');
    tester.widget<DropdownButton<String>>(find.byKey(Key('place-status-${added.id}'))).onChanged!('skipped');
    await tester.pumpAndSettle();
    // Skipped places leave the open list.
    expect(find.text('필사 모임 카페'), findsNothing);
  });

  testWidgets('drafts a message with the place’s own link, copies it and marks it sent', (tester) async {
    final backend = DemoBackend();
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await openConsole(tester, backend);
    await go(tester, 'targets');
    await tester.tap(find.byKey(const Key('place-draft-pl-1')));
    await tester.pumpAndSettle();
    final text = tester.widget<TextField>(find.byKey(const Key('draft-text'))).controller!.text;
    expect(text, contains('https://saenggak.app/i/o-demo'));
    expect(find.textContaining('보내는 건 직접 해 주세요.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('draft-copy')));
    await tester.pumpAndSettle();
    expect(copied, text);
    await tester.tap(find.byKey(const Key('draft-sent')));
    await tester.pumpAndSettle();
    final place = (await backend.personaPlaces('ps-1')).places.firstWhere((p) => p.id == 'pl-1');
    expect(place.status, 'contacted');
    expect(place.linkCode, startsWith('o-demo'));
  });

  testWidgets('sets who signs the drafts, from the draft itself, and the redraft is signed', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'targets');
    await tester.tap(find.byKey(const Key('place-draft-pl-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('보내는 사람이 아직 없어서'), findsOneWidget);
    await tester.tap(find.byKey(const Key('draft-set-sender')));
    await tester.pumpAndSettle();
    // The app's own address and company are filled in to start with.
    expect(tester.widget<TextField>(find.byKey(const Key('sender-email'))).controller!.text, 'support@saenggak.app');
    await tester.tap(find.byKey(const Key('sender-save')));
    await tester.pumpAndSettle();
    expect(find.text('이름, 직함, 이메일을 모두 넣어 주세요.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('sender-name')), '홍길동');
    await tester.enterText(find.byKey(const Key('sender-role')), '대표');
    await tester.tap(find.byKey(const Key('sender-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('보내는 사람이 아직 없어서'), findsNothing);
    final text = tester.widget<TextField>(find.byKey(const Key('draft-text'))).controller!.text;
    expect(text, startsWith('제목: [제휴 문의]'));
    expect(text, contains('홍길동 드림\n대표 · JMB Corporation (생각 Saenggak)\nsupport@saenggak.app'));
    expect((await backend.outreachSender())?.name, '홍길동');
  });

  testWidgets('adds a group by hand and archives it', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'targets');
    await tester.tap(find.byKey(const Key('persona-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('persona-name')), '30대 퇴근길 기록러');
    await tester.tap(find.byKey(const Key('persona-save')));
    await tester.pumpAndSettle();
    expect(find.text('30대 퇴근길 기록러'), findsWidgets);
    await tester.tap(find.byKey(const Key('persona-archive')));
    await tester.pumpAndSettle();
    expect(find.text('활성 1'), findsOneWidget);
    await tester.tap(find.byKey(const Key('persona-archived')));
    await tester.pumpAndSettle();
    expect(find.text('보관함 1'), findsOneWidget);
  });

  testWidgets('saves search keys, and the group then searches with them', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'targets');
    expect(find.textContaining('지금은 Claude 제안만 나와요.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('search-keys')));
    await tester.pumpAndSettle();
    expect(find.text('꺼짐'), findsNWidgets(2));
    await tester.enterText(find.byKey(const Key('search-youtube')), 'AIzaSyTESTKEY123');
    await tester.tap(find.byKey(const Key('search-youtube-save')));
    await tester.pumpAndSettle();
    expect(find.text('켜짐'), findsOneWidget);
    // Let the "saved" toast go, so the next one shows.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('search-naver-save')));
    await tester.tap(find.byKey(const Key('search-naver-save')));
    await tester.pumpAndSettle();
    expect(find.text('Client ID와 Client Secret을 둘 다 넣어 주세요.'), findsOneWidget);
    expect((await backend.searchKeys()).naver, isFalse);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    expect(find.text('Claude 제안과 함께 YouTube 검색으로 찾아요.'), findsOneWidget);
  });
}
