class LyricLine {
  final double time;
  final String text;

  const LyricLine({required this.time, required this.text});
}

final _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final _offsetRe = RegExp(r'^\[offset:([+-]?\d+)\]', caseSensitive: false);

String _decodeEntities(String value) {
  return value
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'&#x27;', caseSensitive: false), "'");
}

double _fractionToMs(String? value) {
  if (value == null || value.isEmpty) return 0;
  final n = int.tryParse(value) ?? 0;
  if (value.length == 1) return n * 100.0;
  if (value.length == 2) return n * 10.0;
  return (int.tryParse(value.substring(0, 3)) ?? 0).toDouble();
}

List<LyricLine> parseLyric(String raw) {
  if (raw.trim().isEmpty) return const [];
  var offset = 0.0;
  final lines = <LyricLine>[];

  for (final sourceLine in raw.split(RegExp(r'\r?\n'))) {
    final offsetMatch = _offsetRe.firstMatch(sourceLine);
    if (offsetMatch != null) {
      offset = (int.tryParse(offsetMatch.group(1) ?? '0') ?? 0) / 1000.0;
      continue;
    }

    final matches = _timeTag.allMatches(sourceLine).toList();
    if (matches.isEmpty) continue;

    final moments = <double>[];
    for (final m in matches) {
      final min = int.tryParse(m.group(1) ?? '');
      final sec = int.tryParse(m.group(2) ?? '');
      if (min == null || sec == null) continue;
      moments.add(min * 60.0 + sec + _fractionToMs(m.group(3)) / 1000.0);
    }
    if (moments.isEmpty) continue;

    final text = _decodeEntities(sourceLine.replaceAll(_timeTag, '').trim());
    if (text.isEmpty) continue;

    for (final t in moments) {
      lines.add(LyricLine(time: (t + offset).clamp(0, double.infinity), text: text));
    }
  }

  lines.sort((a, b) => a.time.compareTo(b.time));
  return lines;
}
