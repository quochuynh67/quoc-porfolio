import 'package:flutter_portfolio/view/media_tool/video_editor/application/audio_insights.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('detects local onsets and sustained quiet ranges', () {
    final peaks = <double>[
      .02,
      .02,
      .02,
      .02,
      .02,
      .1,
      .75,
      .1,
      .12,
      .1,
      .08,
      .7,
      .08,
      .02,
      .02,
      .02,
      .02,
      .02,
      .02,
      .2,
    ];
    final result = analyzeWaveform(peaks, const Duration(seconds: 20));
    expect(result.beats.length, 2);
    expect(result.beats.first, const Duration(seconds: 6));
    expect(result.silences.length, 2);
  });
}
