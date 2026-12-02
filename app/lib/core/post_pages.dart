import 'weighted_length.dart';

/// Long posts are shown, and shared, as two pages instead of one crowded
/// block or card.
///
/// A post is long when it is over [longUnits] weighted units (about 120
/// Korean characters, or 45 English words) or over [longLines] lines. Posts
/// are at most 400 units and 12 lines, so two pages always suffice.
class PostPages {
  PostPages._();

  static const int longUnits = 240;
  static const int longLines = 7;

  static bool isLong(String text) {
    final t = text.trim();
    return WeightedLength.of(t) > longUnits || WeightedLength.lineCount(t) > longLines;
  }

  /// [text] as one page, or as two when it is long. The cut is made at the
  /// paragraph break nearest the middle; failing that at the end of a
  /// sentence, then at a line break, then at a space, then anywhere. Each
  /// page is kept to at least a quarter of the post.
  static List<String> split(String text) {
    final t = text.trim();
    if (!isLong(t)) return [t];
    final total = WeightedLength.of(t);

    // Weighted position at each character index, for distances to the middle.
    final runes = t.runes.toList();
    final pos = List<int>.filled(runes.length + 1, 0);
    for (var i = 0; i < runes.length; i++) {
      pos[i + 1] = pos[i] + (WeightedLength.isWide(runes[i]) ? 2 : 1);
    }
    final s = String.fromCharCodes(runes);
    final min = total ~/ 4;
    final max = total - total ~/ 4;

    int? best(Iterable<int> cuts) {
      int? pick;
      for (final c in cuts) {
        if (c <= 0 || c >= runes.length || pos[c] < min || pos[c] > max) continue;
        if (pick == null || (pos[c] * 2 - total).abs() < (pos[pick] * 2 - total).abs()) pick = c;
      }
      return pick;
    }

    // Cut indexes are rune indexes just after the break.
    Iterable<int> after(RegExp re) => re.allMatches(s).map((m) => _runeIndex(s, m.end));

    final cut =
        best(after(RegExp(r'\n[ \t　]*\n'))) ??
        best(after(RegExp(r'(?:[.!?。！？…]+["”’)」』]*(?=\s)|[다요죠](?=\n))'))) ??
        best(after(RegExp(r'\n'))) ??
        best(after(RegExp(r'[ \t　]'))) ??
        _middle(pos, total);

    final first = String.fromCharCodes(runes.sublist(0, cut)).trim();
    final second = String.fromCharCodes(runes.sublist(cut)).trim();
    if (first.isEmpty || second.isEmpty) return [t];
    return [first, second];
  }

  static int _runeIndex(String s, int codeUnitIndex) => s.substring(0, codeUnitIndex).runes.length;

  static int _middle(List<int> pos, int total) {
    var i = 0;
    while (i < pos.length - 1 && pos[i] * 2 < total) {
      i++;
    }
    return i;
  }
}
