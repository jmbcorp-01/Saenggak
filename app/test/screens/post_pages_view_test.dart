import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/core/post_pages.dart';
import 'package:saenggak/widgets/paged_post_body.dart';
import 'package:saenggak/widgets/share_card.dart';

const long =
    '아침에 창문을 열었더니 공기가 달라져 있었다. 어제까지는 분명 여름 끝자락이었는데 오늘은 가을이 먼저 와서 기다리고 있었다. '
    '계절은 늘 이렇게 예고 없이 바뀐다. 사람 마음도 그런 것 같다. 어느 날 문득 괜찮아져 있고, 어느 날 문득 다시 흔들린다. '
    '그래서 오늘은 그냥 흔들리는 대로 두기로 했다. 바람이 부는 쪽으로 조금 걸어보는 것도 나쁘지 않으니까.';

void main() {
  testWidgets('a long post shows page 1 of 2 and swipes to page 2', (tester) async {
    final pages = PostPages.split(long);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PagedPostBody(long, style: const TextStyle(fontSize: 16))),
      ),
    );
    expect(find.text(pages.first), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.byTooltip('다음 장'), findsOneWidget);
    expect(find.text('밀어서 계속'), findsNothing);

    await tester.fling(find.text(pages.first), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text(pages.last), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);

    await tester.tap(find.byKey(const Key('post-pages-prev')));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('a short post has no page marks', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PagedPostBody('짧은 생각 하나', style: TextStyle(fontSize: 16))),
      ),
    );
    expect(find.byKey(const Key('post-pages')), findsNothing);
  });

  testWidgets('the share sheet makes two cards for a long post', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShareCardSheet(
            body: long,
            typingTime: const Duration(minutes: 3),
            authorName: '나',
            inviteUrl: Future.value(null),
          ),
        ),
      ),
    );
    expect(find.byType(ShareCard), findsNWidgets(2));
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.byKey(const Key('share-card-pages-note')), findsOneWidget);
    expect(find.text('다음 장에 이어져요 →'), findsOneWidget);
    await tester.tap(find.byKey(const Key('share-card-dot-1')));
    await tester.pumpAndSettle();
  });
}
