import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/admin/admin_app.dart';
import 'package:saenggak/api/cognito_auth.dart';
import 'package:saenggak/api/config.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/models/admin.dart';
import 'package:saenggak/models/profile.dart';

/// The console at a PC window's size.
Future<void> openConsole(WidgetTester tester, DemoBackend backend) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AdminApp(backend: backend));
  await tester.pumpAndSettle();
}

Future<void> go(WidgetTester tester, String page) async {
  await tester.tap(find.byKey(Key('nav-$page')));
  await tester.pumpAndSettle();
}

ReviewItem held(String id, String body) => ReviewItem(
  id: id,
  authorId: 'u-minjun',
  authorHandle: 'minjun',
  authorName: '민준',
  body: body,
  blockedReason: 'classifier_declined',
  createdAt: DateTime.now(),
);

void main() {
  testWidgets('opens on what is waiting, with the counts on the sidebar', (tester) async {
    final backend = DemoBackend()..hold(held('h1', '보류한 글'));
    await openConsole(tester, backend);
    expect(find.text('운영 현황'), findsWidgets);
    expect(find.text('검토 대기'), findsWidgets);
    expect(find.text('최근 14일'), findsOneWidget);
    // The review badge on the sidebar.
    expect(find.descendant(of: find.byKey(const Key('nav-review')), matching: find.text('1')), findsOneWidget);
  });

  testWidgets('puts several held posts in the feed at once', (tester) async {
    final backend = DemoBackend()
      ..hold(held('h1', '첫 번째 보류 글'))
      ..hold(held('h2', '두 번째 보류 글'));
    await openConsole(tester, backend);
    await go(tester, 'review');
    expect(find.text('첫 번째 보류 글'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-all')));
    await tester.pumpAndSettle();
    expect(find.text('2개 선택'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bulk-publish')));
    await tester.pumpAndSettle();
    expect(find.text('검토할 글이 없어요.'), findsOneWidget);
    expect(await backend.reviewQueue(), isEmpty);
  });

  testWidgets('groups reports on one post and closes them together', (tester) async {
    final backend = DemoBackend();
    final post = (await backend.feed(lang: 'ko')).items.firstWhere((p) => !p.isMine);
    await backend.report(postId: post.id, reason: 'abuse');
    await backend.report(postId: post.id, reason: 'spam');
    await openConsole(tester, backend);
    await go(tester, 'reports');
    expect(find.text('신고 2건'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bulk-dismiss')));
    await tester.pumpAndSettle();
    expect(find.text('처리할 신고가 없어요.'), findsOneWidget);
    expect(await backend.openReports(), isEmpty);
  });

  testWidgets('takes a post down and puts it back', (tester) async {
    final backend = DemoBackend();
    final post = (await backend.feed(lang: 'ko')).items.first;
    await backend.removePost(post.id, note: '오판');
    await openConsole(tester, backend);
    await go(tester, 'posts');
    await tester.tap(find.text('내림·지움'));
    await tester.pumpAndSettle();
    expect(find.text('관리자가 내림'), findsOneWidget);
    await tester.tap(find.byKey(Key('restore-${post.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '되살리기'));
    await tester.pumpAndSettle();
    expect((await backend.feed(lang: 'ko')).items.any((p) => p.id == post.id), isTrue);
  });

  testWidgets('one person in full: suspend for 7 days and keep a note', (tester) async {
    final backend = DemoBackend();
    await openConsole(tester, backend);
    await go(tester, 'users');
    await tester.tap(find.descendant(of: find.byType(DataTable), matching: find.textContaining('@')).first);
    await tester.pumpAndSettle();
    expect(find.text('회원 상세'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('note-field')), '광고 의심, 지켜보기');
    await tester.tap(find.byKey(const Key('note-save')));
    await tester.pumpAndSettle();
    expect(find.text('광고 의심, 지켜보기'), findsOneWidget);

    await tester.tap(find.byKey(const Key('detail-suspend')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '반복 광고');
    await tester.tap(find.byKey(const Key('suspend-confirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('정지 ~'), findsOneWidget);
    expect(find.text('정지 풀기'), findsOneWidget);
  });

  testWidgets('turns away an account outside the admins group', (tester) async {
    final backend = DemoBackend(
      me: const Profile(id: 'me', handle: 'plain', displayName: '보통', isMe: true),
    );
    await openConsole(tester, backend);
    expect(find.text('관리자 계정이 아니에요.'), findsOneWidget);
    expect(find.byKey(const Key('nav-home')), findsNothing);
  });

  testWidgets('shows the sign-in form in a wide PC window', (tester) async {
    tester.view.physicalSize = const Size(1760, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = CognitoAuth(const ApiConfig(apiUrl: 'https://example.test/api', region: 'us-east-1', clientId: 'c'));
    await tester.pumpWidget(AdminApp(backend: DemoBackend(), auth: auth));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('email')), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('email'))).width, greaterThan(300));
  });
}
