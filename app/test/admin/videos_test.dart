import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/admin/admin_app.dart';
import 'package:saenggak/admin/connect_return.dart';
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
    expect(find.text('올린 곳: 유튜브 쇼츠, 인스타그램 릴스, 틱톡'), findsOneWidget);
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

  test('reads the return from Google, TikTok or Meta, and nothing else', () {
    final r = ConnectReturn.from(Uri.parse('https://saenggak.app/admin/connect/youtube?code=4%2F0Ab&state=s.m'))!;
    expect((r.channel, r.code, r.state, r.error), ('youtube', '4/0Ab', 's.m', null));
    expect(
      ConnectReturn.from(Uri.parse('https://saenggak.app/admin/connect/tiktok?error=access_denied'))!.error,
      'access_denied',
    );
    expect(ConnectReturn.from(Uri.parse('https://saenggak.app/admin/')), isNull);
    expect(
      ConnectReturn.from(Uri.parse('https://saenggak.app/admin/connect/instagram?code=a&state=b'))!.channel,
      'instagram',
    );
    expect(ConnectReturn.from(Uri.parse('https://saenggak.app/admin/connect/facebook?code=a&state=b')), isNull);
    expect(ConnectReturn.from(Uri.parse('https://saenggak.app/admin/connect/youtube')), isNull);
  });

  testWidgets('saves the YouTube app, then the return from Google connects it', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'videos');
    await tester.tap(find.byKey(const Key('video-accounts')));
    await tester.pumpAndSettle();
    expect(find.text('SNS 계정 연결'), findsOneWidget);
    expect(find.text('앱 정보 필요'), findsNWidgets(4));
    expect(find.text('https://saenggak.app/admin/connect/youtube'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('video-app-id-youtube')), '1234-abc.apps.googleusercontent.com');
    await tester.enterText(find.byKey(const Key('video-app-secret-youtube')), 'GOCSPX-secret');
    await tester.tap(find.byKey(const Key('video-app-save-youtube')));
    await tester.pumpAndSettle();
    expect(find.text('로그인 필요'), findsOneWidget);
    expect(find.byKey(const Key('video-connect-youtube')), findsOneWidget);
    final saved = (await backend.videoAccounts()).first;
    expect((saved.hasApp, saved.connected), (true, false));

    // The browser comes back from Google to /admin/connect/youtube.
    tester.view.physicalSize = const Size(1440, 1000);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      AdminApp(
        backend: backend,
        connect: const ConnectReturn(channel: 'youtube', code: 'demo', state: 'demo'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('유튜브 쇼츠 계정을 연결했어요: 생각 Saenggak'), findsOneWidget);
    expect(find.text('계정: 생각 Saenggak'), findsOneWidget);
    expect((await backend.videoAccounts()).first.connected, isTrue);

    await tester.tap(find.byKey(const Key('video-disconnect-youtube')));
    await tester.pumpAndSettle();
    expect((await backend.videoAccounts()).first.connected, isFalse);
  });

  testWidgets('connects Instagram with a token pasted from a unified-login app', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'videos');
    await tester.tap(find.byKey(const Key('video-accounts')));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('video-token-instagram'));
    await tester.ensureVisible(field);
    await tester.enterText(field, 'EAAsystemusertoken1234567890');
    await tester.tap(find.byKey(const Key('video-token-save-instagram')));
    await tester.pumpAndSettle();
    expect(find.text('계정: saenggak80'), findsOneWidget);
    expect((await backend.videoAccounts()).firstWhere((a) => a.channel == 'instagram').connected, isTrue);
  });

  testWidgets('says so when the sign-in was turned down or ran out', (tester) async {
    final backend = DemoBackend();
    await backend.saveVideoApp('tiktok', clientId: 'aw1234567', clientSecret: 'secret-123');
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AdminApp(
        backend: backend,
        connect: const ConnectReturn(channel: 'tiktok', code: 'c', state: 'old'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('연결 요청이 만료됐어요. 15분 안에 마쳐 주세요. 다시 연결해 주세요.'), findsOneWidget);
    expect((await backend.videoAccounts()).last.connected, isFalse);
  });

  testWidgets('posts one now once an account is connected', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'videos');
    await tester.tap(find.byKey(const Key('video-publish-now')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('video-publish-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('올릴 곳에 연결된 계정이 없어요. 설정과 계정 연결을 확인해 주세요.'), findsOneWidget);

    await backend.saveVideoApp('youtube', clientId: '1234-abc.apps', clientSecret: 'GOCSPX-secret');
    await backend.finishVideoConnect('youtube', code: 'demo', state: 'demo');
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tester.tap(find.byKey(const Key('video-publish-now')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('video-publish-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('올리는 중이에요: 유튜브 쇼츠. 몇 분 뒤 예약 탭에서 확인해 주세요.'), findsOneWidget);
    expect((await backend.promoVideos('scheduled')).items.single.id, 'vid-1');
  });

  testWidgets('asks TikTok where a posted video is', (tester) async {
    await openConsole(tester, DemoBackend());
    await go(tester, 'videos');
    await tester.tap(find.text('지난 것'));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('video-tiktok-status'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('틱톡: 알림을 보냈어요. 틱톡 앱 알림에서 눌러 게시해 주세요.'), findsOneWidget);
  });
}
