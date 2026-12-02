import 'package:material_ui/material_ui.dart';

import '../core/app_update.dart';
import '../l10n/l10n.dart';
import '../theme/tokens.dart';
import 'symbol_mark.dart';

/// "새 버전이 있어요" at the top of the feed, until it is closed for that version.
class UpdateCard extends StatelessWidget {
  const UpdateCard({super.key});

  @override
  Widget build(BuildContext context) {
    final update = AppUpdate.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([update, update.dismissed]),
      builder: (context, _) {
        if (!update.showCard) return const SizedBox.shrink();
        return Container(
          key: const Key('update-card'),
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
          decoration: BoxDecoration(
            border: Border.all(color: SgColors.outline),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              const SymbolMark(size: 30, semanticLabel: null),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t('새 버전이 있어요'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      t('{0} 버전이 나왔어요', [update.value.latest]),
                      style: SgText.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('update-open'),
                onPressed: update.openStore,
                style: FilledButton.styleFrom(
                  backgroundColor: SgColors.ink,
                  foregroundColor: SgColors.onInk,
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  textStyle: SgText.label(size: 13.5),
                ),
                child: Text(t('업데이트')),
              ),
              IconButton(
                key: const Key('update-close'),
                tooltip: t('닫기'),
                icon: Icon(Icons.close, size: 18, color: SgColors.muted),
                onPressed: update.dismiss,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The only screen an app below the required version shows.
class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final update = AppUpdate.instance;
    return Scaffold(
      key: const Key('update-required'),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SymbolMark(size: 96, semanticLabel: null),
                        const SizedBox(height: 28),
                        Text(
                          t('업데이트가 필요해요'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: SgColors.ink),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          t('이 버전은 더 이상 쓸 수 없어요. 새 버전으로 업데이트하면 쓰던 글과 기록은 그대로 있어요.'),
                          textAlign: TextAlign.center,
                          style: SgText.small.copyWith(fontSize: 15, height: 1.65),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('update-store'),
                    onPressed: update.openStore,
                    style: FilledButton.styleFrom(
                      backgroundColor: SgColors.ink,
                      foregroundColor: SgColors.onInk,
                      minimumSize: const Size.fromHeight(54),
                      textStyle: SgText.label(size: 16),
                    ),
                    child: Text(update.value.ios ? t('App Store에서 업데이트') : t('Google Play에서 업데이트')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
