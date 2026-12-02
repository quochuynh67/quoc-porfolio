import 'package:flutter_portfolio/view/media_tool/video_editor/domain/video_editor_project.dart';
import 'package:flutter_portfolio/view/media_tool/video_editor/presentation/export_prep.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('animated emoji stickers always export as a frame sequence', () {
    const sticker = EditorOverlay(
      id: 'sticker',
      type: EditorOverlayType.sticker,
      label: '🔥',
      start: Duration.zero,
      duration: Duration(seconds: 2),
    );
    expect(overlayNeedsFrameSequence(sticker), isTrue);
    expect(overlayExportFrameCount(sticker.duration), greaterThan(2));
  });

  test('animated text exports frames while plain text stays a still', () {
    const animated = EditorOverlay(
      id: 'animated',
      type: EditorOverlayType.text,
      label: 'Wave',
      start: Duration.zero,
      duration: Duration(seconds: 2),
      loop: OverlayLoop.wave,
    );
    const plain = EditorOverlay(
      id: 'plain',
      type: EditorOverlayType.text,
      label: 'Plain',
      start: Duration.zero,
      duration: Duration(seconds: 2),
    );
    expect(overlayNeedsFrameSequence(animated), isTrue);
    expect(overlayNeedsFrameSequence(plain), isFalse);
  });
}
