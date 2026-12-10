import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/widgets/reading_focus.dart';

Widget _list({bool scope = true, bool lessMotion = false}) {
  final list = ListView(
    children: [
      for (var i = 0; i < 12; i++)
        SizedBox(
          height: 120,
          child: ReadingFocus(child: Text('post $i', key: Key('post $i'))),
        ),
    ],
  );
  return MediaQuery(
    data: MediaQueryData(size: const Size(400, 800), disableAnimations: lessMotion),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: scope ? ReadingFocusScope(child: list) : list,
    ),
  );
}

double _opacity(WidgetTester tester, String key) =>
    tester.widget<Opacity>(find.ancestor(of: find.byKey(Key(key)), matching: find.byType(Opacity)).first).opacity;

void main() {
  testWidgets('the post at the eye line comes forward and far ones fade', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_list());
    await tester.pump();
    // Eye line at 36% of 800 = 288: inside post 2 (240–360).
    expect(_opacity(tester, 'post 2'), 1);
    expect(_opacity(tester, 'post 6'), ReadingFocusStyle.restOpacity);

    await tester.drag(find.byType(ListView), const Offset(0, -480));
    // Measured after the frame's layout, shown on the next.
    await tester.pump();
    await tester.pump();
    expect(_opacity(tester, 'post 6'), 1);
    expect(_opacity(tester, 'post 4'), lessThan(1));
  });

  testWidgets('outside a list of posts, or with less motion, nothing changes', (tester) async {
    await tester.pumpWidget(_list(scope: false));
    await tester.pump();
    expect(find.byType(Opacity), findsNothing);

    await tester.pumpWidget(_list(lessMotion: true));
    await tester.pump();
    expect(find.byType(Opacity), findsNothing);
  });
}
