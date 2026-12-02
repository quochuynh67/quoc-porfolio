import 'dart:typed_data';

import 'package:flutter_portfolio/view/media_tool/video_editor/application/project_codec.dart';
import 'package:flutter_portfolio/view/media_tool/video_editor/domain/video_editor_project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('project draft round trip preserves media and editing state', () {
    final project = VideoEditorProject(
      aspectRatio: 16 / 9,
      fitContain: true,
      clips: [
        EditorClip(
          id: 'clip',
          name: 'clip.mp4',
          type: EditorAssetType.video,
          bytes: Uint8List.fromList([1, 2, 3]),
          proxyBytes: Uint8List.fromList([8, 9]),
          duration: const Duration(seconds: 4),
          trimStart: const Duration(milliseconds: 500),
          transition: EditorTransition.shader,
          shaderId: 'crosswarp',
          speed: 1.5,
          filter: const EditorFilter(preset: 'vivid', intensity: .7),
        ),
      ],
      overlays: [
        EditorOverlay(
          id: 'overlay',
          type: EditorOverlayType.video,
          label: 'pip',
          start: const Duration(seconds: 1),
          duration: const Duration(seconds: 2),
          video: Uint8List.fromList([4, 5]),
          chromaKeyGreen: true,
          keyframes: const [
            OverlayKeyframe(
              time: Duration(seconds: 1),
              position: Offset(.8, .2),
              scale: 1.4,
              rotation: .2,
            ),
          ],
        ),
      ],
      audioTracks: [
        EditorAudioTrack(
          id: 'music',
          name: 'music.mp3',
          bytes: Uint8List.fromList([6, 7]),
          voiceCleanup: true,
          normalizeLoudness: true,
        ),
      ],
    );

    final restored = decodeProject(encodeProject(project));
    expect(restored.aspectRatio, 16 / 9);
    expect(restored.fitContain, isTrue);
    expect(restored.clips.single.bytes, [1, 2, 3]);
    expect(restored.clips.single.proxyBytes, [8, 9]);
    expect(restored.clips.single.shaderId, 'crosswarp');
    expect(restored.clips.single.speed, 1.5);
    expect(restored.overlays.single.video, [4, 5]);
    expect(restored.overlays.single.chromaKeyGreen, isTrue);
    expect(restored.overlays.single.keyframes.single.position,
        const Offset(.8, .2));
    expect(restored.audioTracks.single.bytes, [6, 7]);
    expect(restored.audioTracks.single.voiceCleanup, isTrue);
    expect(restored.audioTracks.single.normalizeLoudness, isTrue);
  });
}
