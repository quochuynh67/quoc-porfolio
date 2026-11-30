import 'package:flutter_portfolio/view/media_tool/video_editor/application/caption_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses SRT and strips simple markup', () {
    final cues = parseCaptions('''
1
00:00:01,250 --> 00:00:03,500
Hello <b>world</b>

2
00:00:04,000 --> 00:00:05,200
Second line
''');
    expect(cues, hasLength(2));
    expect(cues.first.start, const Duration(milliseconds: 1250));
    expect(cues.first.end, const Duration(milliseconds: 3500));
    expect(cues.first.text, 'Hello world');
  });

  test('parses WebVTT timestamps', () {
    final cues = parseCaptions('''WEBVTT

00:01.000 --> 00:02.750
Caption
''');
    expect(cues.single.text, 'Caption');
    expect(cues.single.start, const Duration(seconds: 1));
  });
}
