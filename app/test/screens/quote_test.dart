import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/core/quote_rules.dart';
import 'package:saenggak/data/app_state.dart';
import 'package:saenggak/models/post.dart';
import 'package:saenggak/screens/quotes_screen.dart';
import 'package:saenggak/widgets/post_tile.dart';
import 'package:saenggak/widgets/quote_ui.dart';

import '../helpers.dart';

const original = '오늘은 아무 말도 하지 않은 시간이 가장 길었다. 그런데 이상하게 그 시간에 나를 가장 많이 들은 것 같다.';
const line = '나도 오늘 그런 시간이 있었어요.';

Post post({
  String id = 'p9',
  bool isMine = false,
  bool isQuote = false,
  QuotedPost? quoteOf,
  List<Quoter> quotedBy = const [],
  int? quoteCount,
  int? quotesLastDay,
}) => Post(
  id: id,
  authorId: isMine ? 'me' : 'u-other',
  authorName: isMine ? '윤서' : '서하',
  authorHandle: isMine ? 'yoonseo' : 'seoha',
  body: isQuote ? line : original,
  lang: 'ko',
  createdAt: DateTime(2026, 12, 10, 9),
  typingTime: const Duration(minutes: 1, seconds: 5),
  empathyCount: 3,
  isMine: isMine,
  isQuote: isQuote,
  quoteOf: quoteOf,
  quotedBy: quotedBy,
  quoteCount: quoteCount,
  quotesLastDay: quotesLastDay,
);

final carried = QuotedPost(
  id: 'p1',
  authorId: 'u-seoha',
  authorName: '서하',
  authorHandle: 'seoha',
  body: original,
  lang: 'ko',
  createdAt: DateTime(2026, 12, 10, 8),
);

Widget host(Widget child) => MaterialApp(home: Scaffold(body: ListView(children: [child])));

void main() {
  group('QuoteRules, as on the server', () {
    test('keeps one line', () => expect(QuoteRules.tidy('  나도\n그랬어요   정말 \r\n '), '나도 그랬어요 정말'));

    test('needs 5 to 80 Korean characters and refuses copies', () {
      expect(QuoteRules.check('좋아요', original), QuoteVerdict.tooShort);
      expect(QuoteRules.check('가' * 81, original), QuoteVerdict.tooLong);
      expect(QuoteRules.check('가' * 80, original), QuoteVerdict.ok);
      expect(QuoteRules.check('그 시간에 나를 가장 많이', original), QuoteVerdict.copied);
      expect(QuoteRules.check('......!!!!??', original), QuoteVerdict.tooShort);
      expect(QuoteRules.check(line, original), QuoteVerdict.ok);
    });
  });

  test('reads a line, the post it carries, its quoters and the writer-only counts', () {
    final p = Post.fromJson({
      'id': 'q1',
      'authorId': 'me',
      'authorName': '윤서',
      'authorHandle': 'yoonseo',
      'body': line,
      'lang': 'ko',
      'createdAt': '2026-12-10 01:02:03+00',
      'editedAt': null,
      'typingMs': 4100,
      'empathyCount': 0,
      'kind': 'quote',
      'quoteOf': {
        'id': 'p1',
        'authorId': 'u1',
        'authorHandle': 'seoha',
        'authorName': '서하',
        'body': original,
        'lang': 'ko',
        'createdAt': '2026-12-10 00:00:00+00',
        'photoUrl': null,
        'translation': {'lang': 'en', 'body': 'Today the silence was longest.'},
      },
      'quotedBy': [
        {'id': 'u2', 'handle': 'daniel', 'name': 'Daniel', 'photoUrl': null},
      ],
      'quotedByMe': true,
      'quoteCount': 7,
      'quotesLastDay': 3,
    }, myId: 'me');
    expect(p.isQuote, isTrue);
    expect(p.editable, isFalse);
    expect(p.quoteOf?.authorHandle, 'seoha');
    expect(p.quoteOf?.translation, 'Today the silence was longest.');
    expect(p.quotedBy.single.name, 'Daniel');
    expect((p.quoteCount, p.quotesLastDay, p.quotedByMe), (7, 3, true));
    // A line passes on the post it carries.
    expect(p.quoteTarget?.id, 'p1');

    final gone = Post.fromJson({
      'id': 'q2',
      'authorId': 'u3',
      'authorName': 'x',
      'authorHandle': 'x',
      'body': line,
      'lang': 'ko',
      'createdAt': '2026-12-10 01:02:03+00',
      'typingMs': 1,
      'empathyCount': 0,
      'kind': 'quote',
      'quoteOf': null,
    }, myId: 'me');
    expect((gone.isQuote, gone.quoteOf, gone.quoteTarget), (true, null, null));
  });

  testWidgets('a line shows the post it carries, and opens it', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      host(PostTile(post: post(isQuote: true, quoteOf: carried), onOpenQuoted: () => opened++, onQuote: () {})),
    );
    expect(find.text(line), findsOneWidget);
    expect(find.text(original), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quoted-p1')));
    expect(opened, 1);
  });

  testWidgets('a line whose post is gone says so', (tester) async {
    await tester.pumpWidget(host(PostTile(post: post(isQuote: true))));
    expect(find.text('원글이 지워졌거나 볼 수 없어요.'), findsOneWidget);
  });

  testWidgets('others see who added a line, never how many', (tester) async {
    const quoters = [
      Quoter(id: 'a', handle: 'daniel', name: 'Daniel'),
      Quoter(id: 'b', handle: 'haru', name: '하루'),
    ];
    await tester.pumpWidget(host(PostTile(post: post(quotedBy: quoters), onQuote: () {}, onOpenQuotes: () {})));
    expect(find.text('Daniel님 등이 한 줄을 덧붙였어요'), findsOneWidget);
    expect(find.byKey(const ValueKey('quote-p9')), findsOneWidget);
    expect(find.byKey(const ValueKey('my-quotes-p9')), findsNothing);
  });

  testWidgets('the writer sees the count on their own post, and no 퍼가기 button', (tester) async {
    var opened = 0;
    await tester.pumpWidget(host(PostTile(post: post(isMine: true, quoteCount: 7), onOpenQuotes: () => opened++)));
    expect(find.byKey(const ValueKey('quote-p9')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('my-quotes-p9')));
    expect(opened, 1);
  });

  testWidgets('the writer\'s numbers are marked as theirs alone; others get only the lines', (tester) async {
    final state = AppState(backend: DemoBackend());
    await tester.pumpWidget(MaterialApp(home: QuotesScreen(state: state, post: post(isMine: true, quoteCount: 7, quotesLastDay: 3))));
    await tester.pumpAndSettle();
    expect(find.text('나에게만 보여요'), findsOneWidget);
    expect(find.byKey(const Key('my-quote-count')), findsOneWidget);
    expect(find.text('오늘 +3'), findsOneWidget);
    expect(find.text('아직 덧붙인 한 줄이 없어요.'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: QuotesScreen(state: state, post: post(id: 'p8'))));
    await tester.pumpAndSettle();
    expect(find.text('나에게만 보여요'), findsNothing);
  });

  testWidgets('a hand-typed line is passed on and the post shows as quoted', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var now = DateTime(2026, 12, 10, 9);
    final state = AppState(backend: DemoBackend(clock: () => now), clock: () => now);
    await state.start();
    final target = state.feed.firstWhere((p) => p.id == 'p1');
    bool? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => saved = await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => QuoteSheet(state: state, target: QuotedPost.of(target), clock: () => now),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('한 줄 덧붙여 퍼가기'), findsOneWidget);
    expect(find.text('퍼간 수는 서하님에게만 보여요. 덧붙인 한 줄은 내 글로 피드에 올라가요.'), findsOneWidget);

    // Copying the post keeps the button off.
    await tester.showKeyboard(find.byKey(const Key('quote-line')));
    await typeLikeAPerson(tester, '그 시간에 나를 가장 많이', (d) => now = now.add(d));
    expect(tester.widget<FilledButton>(find.byKey(const Key('quote-send'))).onPressed, isNull);
    expect(find.text('원글을 옮겨 적은 줄은 안 돼요'), findsOneWidget);

    await typeLikeAPerson(tester, ' 들었다는 말이 좋아요', (d) => now = now.add(d), start: '그 시간에 나를 가장 많이');
    await tester.tap(find.byKey(const Key('quote-send')));
    await tester.pumpAndSettle();

    expect(saved, isTrue);
    final quoted = state.feed.firstWhere((p) => p.id == 'p1');
    expect(quoted.quotedByMe, isTrue);
    final mine = state.feed.firstWhere((p) => p.isQuote);
    expect(mine.body, '그 시간에 나를 가장 많이 들었다는 말이 좋아요');
    expect(mine.quoteOf?.id, 'p1');
    expect(mine.editable, isFalse);
  });
}
