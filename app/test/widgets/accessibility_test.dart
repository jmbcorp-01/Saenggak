import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/api/demo_backend.dart';
import 'package:saenggak/screens/human_check_screen.dart';
import 'package:saenggak/theme/tokens.dart';
import 'package:saenggak/widgets/post_tile.dart';
import 'package:saenggak/widgets/pressable.dart';
import 'package:saenggak/widgets/quote_ui.dart';
import 'package:saenggak/widgets/reading_focus.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Color _faded(Color fg, Color bg, double opacity) => Color.lerp(bg, fg, opacity)!;

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  humanCheckTests();

  testWidgets('a screen reader can press the empathy and quote buttons', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      _app(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmpathyButton(active: false, count: 3, onTap: () => taps++),
            QuoteButton(done: false, onTap: () => taps++),
          ],
        ),
      ),
    );
    tester.semantics.tap(find.semantics.byLabel(RegExp('공감 3')));
    tester.semantics.tap(find.semantics.byLabel('한 줄 덧붙여 퍼가기'));
    expect(taps, 2);
    handle.dispose();
  });

  testWidgets('Tab reaches a Pressable, Enter presses it, and a ring shows', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(Pressable(onTap: () => taps++, child: const SizedBox(width: 80, height: 48))));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final ring = tester.widget<DecoratedBox>(
      find.descendant(of: find.byType(KeyFocus), matching: find.byType(DecoratedBox)).first,
    );
    expect((ring.decoration as BoxDecoration).border, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(taps, 2);
  });

  test('words on the accent read at 4.5:1 in both palettes', () {
    for (final p in [SgPalette.light, SgPalette.dark]) {
      SgColors.use(p);
      expect(_contrast(SgColors.onAccent, SgColors.accentFill), greaterThanOrEqualTo(4.5));
    }
    SgColors.use(SgPalette.light);
  });

  test('faded posts in a list still read at 4.5:1', () {
    for (final p in [SgPalette.light, SgPalette.dark]) {
      final rest = _faded(p.ink, p.surface, ReadingFocusStyle.restOpacity);
      expect(_contrast(rest, p.surface), greaterThanOrEqualTo(4.5), reason: '${p.brightness}');
    }
  });

  test('text field edges stand out 3:1', () {
    for (final p in [SgPalette.light, SgPalette.dark]) {
      expect(_contrast(p.muted, p.surface), greaterThanOrEqualTo(3));
    }
  });
}

void humanCheckTests() {
  testWidgets('someone who cannot type by hand can speak the check phrase', (tester) async {
    bool? passed;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => passed = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => HumanCheckScreen(backend: DemoBackend(), lang: 'ko')),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('check-help')), findsOneWidget);

    // A whole phrase at once is refused while typing by hand...
    await tester.enterText(find.byKey(const Key('check-input')), DemoBackend.demoCheckPhrase);
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('check-input'))).controller!.text, isEmpty);

    // ...and taken once voice input is on.
    await tester.tap(find.byKey(const Key('check-voice')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('check-input')), DemoBackend.demoCheckPhrase);
    await tester.pump();
    await tester.tap(find.byKey(const Key('check-submit')));
    await tester.pumpAndSettle();
    expect(passed, isTrue);
  });
}
