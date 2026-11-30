import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saenggak/screens/start_screen.dart';
import 'package:saenggak/widgets/app_qr.dart';

Future<void> show(WidgetTester tester, Size size, StartScreen screen) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  testWidgets('the web on a computer shows a QR code to install the app', (tester) async {
    await show(
      tester,
      const Size(1440, 900),
      StartScreen(onSignUp: () {}, onSignIn: () {}, showInstallQr: true, showInstallButton: false),
    );
    expect(find.byType(AppQr), findsOneWidget);
    expect(find.text('휴대폰으로 앱 설치'), findsOneWidget);
    expect(find.text('앱 설치하기'), findsNothing);
  });

  testWidgets('the web on a phone shows an app button instead', (tester) async {
    await show(
      tester,
      const Size(390, 844),
      StartScreen(onSignUp: () {}, onSignIn: () {}, showInstallQr: false, showInstallButton: true),
    );
    expect(find.text('앱 설치하기'), findsOneWidget);
    expect(find.byType(AppQr), findsNothing);
  });

  testWidgets('the installed app shows neither', (tester) async {
    // Tests run outside a browser, as the installed app does.
    await show(tester, const Size(1440, 900), StartScreen(onSignUp: () {}, onSignIn: () {}));
    expect(find.byType(AppQr), findsNothing);
    expect(find.text('앱 설치하기'), findsNothing);
  });
}
