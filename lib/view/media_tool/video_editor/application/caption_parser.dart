class CaptionCue {
  const CaptionCue(this.start, this.end, this.text);
  final Duration start;
  final Duration end;
  final String text;
}

List<CaptionCue> parseCaptions(String source) {
  final normalized = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final blocks = normalized.split(RegExp(r'\n\s*\n'));
  final cues = <CaptionCue>[];
  final timing = RegExp(
    r'(\d{1,2}:)?(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*'
    r'(\d{1,2}:)?(\d{2}):(\d{2})[,.](\d{3})',
  );
  for (final block in blocks) {
    final lines =
        block.split('\n').where((line) => line.trim().isNotEmpty).toList();
    final timingIndex = lines.indexWhere((line) => timing.hasMatch(line));
    if (timingIndex < 0) continue;
    final match = timing.firstMatch(lines[timingIndex])!;
    Duration at(int offset) => Duration(
          hours:
              int.tryParse((match.group(offset) ?? '0').replaceAll(':', '')) ??
                  0,
          minutes: int.parse(match.group(offset + 1)!),
          seconds: int.parse(match.group(offset + 2)!),
          milliseconds: int.parse(match.group(offset + 3)!),
        );
    final start = at(1);
    final end = at(5);
    final text = lines
        .skip(timingIndex + 1)
        .join('\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .trim();
    if (text.isNotEmpty && end > start) cues.add(CaptionCue(start, end, text));
  }
  return cues..sort((a, b) => a.start.compareTo(b.start));
}
