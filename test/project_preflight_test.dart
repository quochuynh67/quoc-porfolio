import 'dart:typed_data';

import 'package:flutter_portfolio/view/media_tool/video_editor/application/project_preflight.dart';
import 'package:flutter_portfolio/view/media_tool/video_editor/domain/video_editor_project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('small project is ready for local export', () {
    final project = VideoEditorProject(clips: [
      EditorClip(
        id: 'a',
        name: 'a.mp4',
        type: EditorAssetType.video,
        bytes: Uint8List(1024),
      ),
    ]);
    final report = inspectProject(project, 720);
    expect(report.risky, isFalse);
    expect(report.recommendedShortSide, 1080);
    expect(report.issues.single.severity, PreflightSeverity.info);
  });

  test('animated overlays contribute render frames and memory', () {
    final project = VideoEditorProject(
      clips: [
        EditorClip(
          id: 'a',
          name: 'a.mp4',
          type: EditorAssetType.video,
          bytes: Uint8List(1024),
        ),
      ],
      overlays: const [
        EditorOverlay(
          id: 'o',
          type: EditorOverlayType.text,
          label: 'Hello',
          start: Duration.zero,
          duration: Duration(seconds: 2),
          enter: OverlayEnter.fade,
        ),
      ],
    );
    final report = inspectProject(project, 1080);
    expect(report.renderFrames, 40);
    expect(report.estimatedWorkingBytes, greaterThan(report.inputBytes));
  });
}
