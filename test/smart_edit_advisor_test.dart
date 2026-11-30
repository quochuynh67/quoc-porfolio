import 'dart:typed_data';

import 'package:flutter_portfolio/view/media_tool/video_editor/application/smart_edit_advisor.dart';
import 'package:flutter_portfolio/view/media_tool/video_editor/domain/video_editor_project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('advisor reports actionable timeline and privacy-safe recommendations',
      () {
    final report = const SmartEditAdvisor().inspect(VideoEditorProject(
      clips: [
        EditorClip(
          id: 'a',
          name: 'a.mp4',
          type: EditorAssetType.video,
          bytes: Uint8List(0),
          duration: Duration(seconds: 8),
        ),
        EditorClip(
          id: 'b',
          name: 'b.mp4',
          type: EditorAssetType.video,
          bytes: Uint8List(0),
          duration: Duration(seconds: 2),
          transition: EditorTransition.none,
        ),
      ],
      audioTracks: [
        EditorAudioTrack(id: 'm', name: 'music', bytes: Uint8List(0)),
      ],
    ));

    expect(report.score, lessThan(100));
    expect(
        report.suggestions.map((e) => e.kind),
        containsAll([
          EditSuggestionKind.pacing,
          EditSuggestionKind.transition,
          EditSuggestionKind.audio,
          EditSuggestionKind.captions,
          EditSuggestionKind.performance,
        ]));
  });
}
