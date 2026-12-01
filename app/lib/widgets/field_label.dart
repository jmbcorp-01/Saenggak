import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../theme/tokens.dart';

/// A field label with a red `*` when the field must be filled in, or
/// "(선택)" after it when it may be left empty.
Widget fieldLabel(String text, {bool required = true}) => Text.rich(
  TextSpan(
    text: text,
    children: [
      if (required)
        TextSpan(
          text: ' *',
          style: TextStyle(color: SgColors.accentText, fontWeight: FontWeight.w700),
        )
      else
        TextSpan(text: ' ${t('(선택)')}'),
    ],
  ),
);

/// The line that explains the `*`.
class RequiredNote extends StatelessWidget {
  const RequiredNote({super.key});

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '* ',
          style: TextStyle(color: SgColors.accentText, fontWeight: FontWeight.w700),
        ),
        TextSpan(text: t('표시는 꼭 입력해야 하는 항목이에요.')),
      ],
    ),
    style: SgText.small,
  );
}
