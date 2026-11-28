import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../theme/tokens.dart';

/// Asks for an optional note (a reason) before an admin action. Null when
/// cancelled.
Future<String?> askNote(BuildContext context, {required String title, required String action}) {
  final note = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: note,
        autofocus: true,
        maxLength: 200,
        decoration: InputDecoration(labelText: t('사유 (기록용)')),
        onSubmitted: (_) => Navigator.pop(context, note.text.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('취소'))),
        TextButton(
          onPressed: () => Navigator.pop(context, note.text.trim()),
          style: TextButton.styleFrom(foregroundColor: SgColors.accentText),
          child: Text(action),
        ),
      ],
    ),
  );
}
