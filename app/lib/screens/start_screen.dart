import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/links.dart';
import '../l10n/l10n.dart';
import '../theme/tokens.dart';
import '../widgets/app_qr.dart';
import '../widgets/appear.dart';
import '../widgets/drawn_symbol.dart';

/// On the web, whether the browser is on a phone or tablet, where the app
/// can be installed straight from a button. The installed app never shows
/// either way to the stores.
bool get _webOnPhone =>
    kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);

/// First screen: what the app is, and the way in.
class StartScreen extends StatelessWidget {
  const StartScreen({
    super.key,
    required this.onSignUp,
    required this.onSignIn,
    this.showInstallButton,
    this.showInstallQr,
  });

  final VoidCallback onSignUp;
  final VoidCallback onSignIn;

  /// The app button for the web on a phone; follows the browser unless set.
  final bool? showInstallButton;

  /// The QR code for the web on a computer; follows the browser unless set.
  final bool? showInstallQr;

  bool get _installButton => showInstallButton ?? _webOnPhone;
  bool get _installQr => showInstallQr ?? (kIsWeb && !_webOnPhone);

  /// The site's /get sends a phone to its store.
  static Future<void> _openStore() =>
      launchUrl(kIsWeb ? Uri.base.resolve('/get') : Uri.parse(appGetUrl), webOnlyWindowName: '_self');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            // Wide screens: the symbol large on the left, the words and the
            // way in on the right.
            if (c.maxWidth >= 900) {
              return MouseArea(
                child: Row(
                  children: [
                    Expanded(
                      child: Center(
                        child: LeanToMouse(
                          child: DrawnSymbol(
                            size: math.min(c.maxHeight * 0.55, 380),
                            delay: const Duration(milliseconds: 400),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 460,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(SgSpace.xl, SgSpace.xxl, 64, SgSpace.xxl),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Appear(delay: const Duration(milliseconds: 500), child: _headline(48)),
                            const SizedBox(height: 56),
                            Appear(delay: const Duration(milliseconds: 800), child: _actions()),
                            if (_installQr) ...[
                              const SizedBox(height: 40),
                              Appear(delay: const Duration(milliseconds: 1000), child: _installCard()),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            // Phones, and tablets with the same layout in a narrower column.
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                // Scrolls only when the words do not fit, as on a short
                // screen or with large text.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(32, 40, 32, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: math.max(0, c.maxHeight - 64)),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Center(child: DrawnSymbol(size: 44, breaths: 0, delay: Duration(milliseconds: 400))),
                          const Spacer(),
                          const SizedBox(height: SgSpace.xl),
                          Appear(delay: const Duration(milliseconds: 400), child: _headline(34)),
                          const SizedBox(height: SgSpace.xl),
                          const Spacer(),
                          Appear(delay: const Duration(milliseconds: 600), child: _actions()),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _headline(double size) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        t('사람이 직접 쓴\n생각만 있는 곳.'),
        style: TextStyle(
          fontSize: size,
          height: 1.3,
          fontWeight: FontWeight.w700,
          letterSpacing: -size / 34,
          color: SgColors.ink,
        ),
      ),
      const SizedBox(height: 16),
      Text(
        // On a wide screen the two sentences sit on their own lines.
        size > 40 ? t('AI도, 붙여넣기도 없이.\n하루에 한 생각이라도 당신의 손으로.') : t('AI도, 붙여넣기도 없이. 하루에 한 생각이라도 당신의 손으로.'),
        style: TextStyle(fontSize: size > 40 ? 18 : 16, height: 1.6, color: SgColors.muted),
      ),
    ],
  );

  Widget _actions() {
    final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(25));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HoverLift(
          child: FilledButton(
            onPressed: onSignUp,
            style: FilledButton.styleFrom(
              backgroundColor: SgColors.ink,
              foregroundColor: SgColors.onInk,
              minimumSize: const Size.fromHeight(50),
              shape: pill,
              textStyle: SgText.label(size: 16, weight: FontWeight.w700),
            ),
            child: Text(t('계정 만들기')),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: Divider()),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(t('이미 계정이 있나요?'), style: SgText.small),
            ),
            Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 12),
        HoverLift(
          child: OutlinedButton(
            onPressed: onSignIn,
            style: OutlinedButton.styleFrom(
              foregroundColor: SgColors.accentText,
              side: BorderSide(color: SgColors.outline),
              minimumSize: const Size.fromHeight(50),
              shape: pill,
              textStyle: SgText.label(size: 16, weight: FontWeight.w700),
            ),
            child: Text(t('로그인')),
          ),
        ),
        if (_installButton) ...[
          const SizedBox(height: 12),
          HoverLift(
            child: TextButton.icon(
              onPressed: _openStore,
              icon: const Icon(Icons.download_rounded, size: 20),
              label: Text(t('앱 설치하기')),
              style: TextButton.styleFrom(
                foregroundColor: SgColors.ink,
                backgroundColor: SgColors.raised,
                minimumSize: const Size.fromHeight(50),
                shape: pill,
                textStyle: SgText.label(size: 16, weight: FontWeight.w700),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final (code, name) in const [('ko', '한국어'), ('en', 'English')])
              TextButton(
                onPressed: () => AppLang.instance.set(code),
                style: TextButton.styleFrom(
                  foregroundColor: AppLang.instance.value == code ? SgColors.ink : SgColors.muted,
                ),
                child: Semantics(
                  selected: AppLang.instance.value == code,
                  child: Text(
                    name,
                    style: TextStyle(fontWeight: AppLang.instance.value == code ? FontWeight.w700 : FontWeight.w400),
                  ),
                ),
              ),
          ],
        ),
        _footer(),
      ],
    );
  }

  /// The terms, the privacy policy and the official YouTube channel.
  Widget _footer() {
    final style = TextButton.styleFrom(
      foregroundColor: SgColors.muted,
      textStyle: SgText.label(size: 13, weight: FontWeight.w400),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(0, 32),
    );
    return Wrap(
      key: const Key('start-footer'),
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(style: style, onPressed: () => openPage('terms.html'), child: Text(t('이용약관'))),
        TextButton(style: style, onPressed: () => openPage('privacy.html'), child: Text(t('개인정보 처리방침'))),
        TextButton.icon(
          key: const Key('start-youtube'),
          style: style,
          onPressed: () => launchUrl(Uri.parse(youtubeChannelUrl), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.smart_display, size: 18, color: Color(0xFFFF0000)),
          label: const Text('YouTube'),
        ),
      ],
    );
  }

  /// For the web on a computer: scan to install on the phone.
  Widget _installCard() => Row(
    children: [
      const AppQr(size: 104),
      const SizedBox(width: SgSpace.lg),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('휴대폰으로 앱 설치'), style: SgText.label(size: 15)),
            const SizedBox(height: 6),
            Text(
              t('카메라로 스캔하면 App Store나 Google Play로 바로 열려요.'),
              style: TextStyle(fontSize: 13, height: 1.5, color: SgColors.muted),
            ),
          ],
        ),
      ),
    ],
  );
}
