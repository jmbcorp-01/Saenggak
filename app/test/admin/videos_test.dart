import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/models/video.dart';

import 'console_test.dart' show go, openConsole;

void main() {
  test('reads a video with its review and checks', () {
    final v = PromoVideo.fromJson({
      'id': 'a',
      'day': '2026-12-01',
      'template': 'rain-window',
      'status': 'rendered',
      'script': {
        'lines': ['한 줄', '두 줄'],
        'question': '오늘은?',
        'tagline': '',
      },
      'caption': '캡션',
      'linkCode': 'v-1',
      'score': 91,
      'review': {
        'score': 91,
        'blockers': ['readability'],
        'parts': {'hook': 9},
        'notes': '좋아요',
      },
      'checks': {'durationS': 18.03},
      'posted': {'youtube': 'yt1'},
      'videoUrl': 'https://s.app/v.mp4',
    });
    expect(v.lines, ['한 줄', '두 줄']);
    expect(v.blockers, ['readability']);
    expect(v.parts, {'hook': 9});
    expect(v.durationS, 18.03);
    expect(v.posted, {'youtube': 'yt1'});
    expect(VideoAutoSettings.fromJson({}).enabled, isFalse);
  });

  testWidgets('shows today’s videos with their score, and approves one for tonight', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'videos');
    expect(find.text('비 오는 버스 창'), findsOneWidget);
    expect(find.text('91점'), findsOneWidget);
    expect(find.text('읽기 어려움'), findsOneWidget);
    expect(find.text('자동 게시 꺼짐'), findsOneWidget);
    await tester.tap(find.byKey(const Key('video-approve')).first);
    await tester.pumpAndSettle();
    expect(find.text('승인했어요. 오늘 밤 9시에 올라가요.'), findsOneWidget);
    expect((await backend.promoVideos('scheduled')).items.single.id, 'vid-1');
    expect((await backend.promoVideos('review')).items.single.id, 'vid-2');
  });

  testWidgets('skips one and puts it back from the past tab', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'videos');
    await tester.ensureVisible(find.byKey(const Key('video-skip')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('video-skip')).last);
    await tester.pumpAndSettle();
    expect((await backend.promoVideos('done')).items.map((v) => v.status), containsAll(['skipped', 'posted']));
    await tester.tap(find.text('지난 것'));
    await tester.pumpAndSettle();
    expect(find.text('올린 곳: 유튜브 쇼츠, 인스타그램 릴스'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('video-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('video-back')));
    await tester.pumpAndSettle();
    expect((await backend.promoVideos('review')).items, hasLength(2));
  });

  testWidgets('turns auto-posting on only after a confirmation', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'videos');
    await tester.tap(find.byKey(const Key('video-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('video-auto-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('video-settings-save')));
    await tester.pumpAndSettle();
    expect(find.text('자동 게시를 켤까요?'), findsOneWidget);
    await tester.tap(find.text('취소').last);
    await tester.pumpAndSettle();
    expect((await backend.promoVideos('review')).settings.enabled, isFalse);

    await tester.tap(find.byKey(const Key('video-settings-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('video-auto-confirm')));
    await tester.pumpAndSettle();
    expect((await backend.promoVideos('review')).settings.enabled, isTrue);
    expect(find.text('자동 게시 켜짐'), findsOneWidget);
  });
}
