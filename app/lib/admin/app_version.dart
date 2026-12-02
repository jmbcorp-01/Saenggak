import 'package:material_ui/material_ui.dart';

import '../api/backend.dart';
import '../l10n/l10n.dart';
import '../models/app_version.dart';
import '../theme/tokens.dart';
import 'common.dart';

/// The console's "앱 버전" dialog: the latest and required version for each
/// store, read by the app at start. Saved at once, without a deploy.
Future<void> showAppVersionDialog(BuildContext context, Backend backend) async {
  final AppVersions current;
  try {
    current = await backend.adminAppVersions();
  } catch (e) {
    if (context.mounted) toast(context, failure(e));
    return;
  }
  if (!context.mounted) return;
  final saved = await showDialog<AppVersions>(
    context: context,
    builder: (_) => _AppVersionDialog(current: current, backend: backend),
  );
  if (saved != null && context.mounted) toast(context, t('앱 버전을 저장했어요. 앱을 다시 열 때부터 적용돼요.'));
}

class _AppVersionDialog extends StatefulWidget {
  const _AppVersionDialog({required this.current, required this.backend});

  final AppVersions current;
  final Backend backend;

  @override
  State<_AppVersionDialog> createState() => _AppVersionDialogState();
}

class _AppVersionDialogState extends State<_AppVersionDialog> {
  late final _iosLatest = TextEditingController(text: widget.current.ios.latest);
  late final _iosRequired = TextEditingController(text: widget.current.ios.required);
  late final _androidLatest = TextEditingController(text: widget.current.android.latest);
  late final _androidRequired = TextEditingController(text: widget.current.android.required);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_iosLatest, _iosRequired, _androidLatest, _androidRequired]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The form as versions, or null with [_error] set.
  AppVersions? _read() {
    StoreVersions? store(TextEditingController latest, TextEditingController required) {
      final l = latest.text.trim(), r = required.text.trim();
      if (!isVersion(l) || !isVersion(r)) {
        _error = t('버전은 1.0.4처럼 숫자와 점으로 적어 주세요.');
        return null;
      }
      if (l.isNotEmpty && r.isNotEmpty && compareVersions(r, l) > 0) {
        _error = t('꼭 필요한 버전은 최신 버전보다 높을 수 없어요.');
        return null;
      }
      return StoreVersions(latest: l, required: r);
    }

    final ios = store(_iosLatest, _iosRequired);
    if (ios == null) return null;
    final android = store(_androidLatest, _androidRequired);
    if (android == null) return null;
    return AppVersions(ios: ios, android: android);
  }

  Future<void> _save() async {
    final v = _read();
    if (v == null) {
      setState(() {});
      return;
    }
    setState(() => (_saving = true, _error = null));
    try {
      final saved = await widget.backend.saveAppVersions(v);
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) setState(() => (_saving = false, _error = failure(e)));
    }
  }

  Widget _row(String label, String? note, TextEditingController c, Key key) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 15, color: SgColors.ink)),
              if (note != null) Text(note, style: SgText.small.copyWith(fontSize: 12.5)),
            ],
          ),
        ),
        const SizedBox(width: 16),
        SizedBox(
          width: 96,
          child: TextField(
            key: key,
            controller: c,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: SgText.mono.copyWith(fontSize: 15, color: SgColors.ink),
            decoration: const InputDecoration(isDense: true, hintText: '-'),
          ),
        ),
      ],
    ),
  );

  Widget _store(String name, TextEditingController latest, TextEditingController required, String id) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 16),
      Text(name, style: SgText.small.copyWith(fontWeight: FontWeight.w600)),
      _row(t('최신 버전'), t('이보다 낮으면 피드에 "새 버전이 있어요" 카드'), latest, Key('$id-latest')),
      _row(t('꼭 필요한 버전'), t('이보다 낮으면 업데이트 전에는 앱을 쓸 수 없어요'), required, Key('$id-required')),
    ],
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('앱 버전')),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t('스토어에 출시된 뒤에 올려 주세요. 심사 중일 때 올리면 아직 받을 수 없는 버전을 안내하게 돼요. 비워 두면 안내하지 않아요.'),
              style: SgText.small.copyWith(height: 1.55),
            ),
            _store('iPhone (App Store)', _iosLatest, _iosRequired, 'ios'),
            _store('Android (Google Play)', _androidLatest, _androidRequired, 'android'),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: SgText.small.copyWith(color: SgColors.accentText)),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(t('취소'))),
      FilledButton(key: const Key('app-version-save'), onPressed: _saving ? null : _save, child: Text(t('저장'))),
    ],
  );
}
