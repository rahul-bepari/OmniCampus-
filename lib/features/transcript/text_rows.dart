/// Pure Dart. Rebuilds visual text lines from positioned words, the same idea as the web version's
/// "group by y, then join" step. Independent of any PDF library, so it is unit-testable.
class PositionedWord {
  const PositionedWord(this.text, {required this.left, required this.top, required this.height});
  final String text;
  final double left, top, height;
  double get centerY => top + height / 2;
}

/// Words of ONE page -> text with one line per visual row, words ordered left to right.
String wordsToRows(List<PositionedWord> words) {
  final ws = words.where((w) => w.text.trim().isNotEmpty).toList();
  if (ws.isEmpty) return '';
  final heights = ws.map((w) => w.height).where((h) => h > 0).toList()..sort();
  final median = heights.isEmpty ? 8.0 : heights[heights.length ~/ 2];
  final tolerance = median * 0.5 < 2.0 ? 2.0 : median * 0.5;

  ws.sort((a, b) => a.centerY.compareTo(b.centerY));
  final rows = <List<PositionedWord>>[];
  final centers = <double>[];
  for (final w in ws) {
    if (rows.isNotEmpty && (w.centerY - centers.last).abs() <= tolerance) {
      rows.last.add(w);
      centers[centers.length - 1] = rows.last.map((x) => x.centerY).reduce((a, b) => a + b) / rows.last.length;
    } else {
      rows.add([w]);
      centers.add(w.centerY);
    }
  }
  final buf = StringBuffer();
  for (final r in rows) {
    r.sort((a, b) => a.left.compareTo(b.left));
    buf.writeln(r.map((w) => w.text.trim()).join(' '));
  }
  return buf.toString();
}
