import 'weighted_length.dart';

/// 퍼가기 (quote) line rules, kept identical to backend/src/rules/quote.ts.
/// See QUOTES.md at the repository root.
class QuoteRules {
  QuoteRules._();

  /// 5 to 80 Korean characters, or 10 to 160 Latin ones (weighted units).
  static const int minUnits = 10;
  static const int maxUnits = 160;

  /// The line as kept: one line, inner runs of spaces cut to one.
  static String tidy(String text) => text.replaceAll(RegExp('[\r\n\t　 ]+'), ' ').trim();

  static String _bare(String text) => text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  /// Checks a tidied line against the post it quotes.
  static QuoteVerdict check(String line, String original) {
    final units = WeightedLength.of(line);
    if (units < minUnits) return QuoteVerdict.tooShort;
    if (units > maxUnits) return QuoteVerdict.tooLong;
    final b = _bare(line);
    if (b.isEmpty) return QuoteVerdict.tooShort;
    if (_bare(original).contains(b)) return QuoteVerdict.copied;
    return QuoteVerdict.ok;
  }
}

enum QuoteVerdict { ok, tooShort, tooLong, copied }
