import 'package:flutter_portfolio/view/media_tool/video_editor/application/timeline_lanes.dart';
import 'package:flutter_portfolio/view/media_tool/video_editor/domain/video_editor_project.dart';
import 'package:flutter_test/flutter_test.dart';

EditorOverlay overlay(
  String id,
  Duration start,
  Duration duration, {
  EditorOverlayType type = EditorOverlayType.sticker,
}) =>
    EditorOverlay(
      id: id,
      type: type,
      label: id,
      start: start,
      duration: duration,
    );

void main() {
  test('same-start stickers occupy distinct selectable lanes', () {
    final items = [
      overlay('a', Duration.zero, const Duration(seconds: 3)),
      overlay('b', Duration.zero, const Duration(seconds: 2)),
      overlay('c', Duration.zero, const Duration(seconds: 1)),
    ];
    final layout = packOverlayLanes(items);
    expect(layout.stickerLaneCount, 3);
    expect(items.map(layout.laneOf).toSet(), hasLength(3));
  });

  test('non-overlapping items reuse a lane and text is independent', () {
    final first = overlay('a', Duration.zero, const Duration(seconds: 1));
    final second = overlay(
      'b',
      const Duration(seconds: 1),
      const Duration(seconds: 1),
    );
    final text = overlay(
      'text',
      Duration.zero,
      const Duration(seconds: 2),
      type: EditorOverlayType.text,
    );
    final layout = packOverlayLanes([first, second, text]);
    expect(layout.laneOf(first), layout.laneOf(second));
    expect(layout.stickerLaneCount, 1);
    expect(layout.textLaneCount, 1);
  });

  test('layout is deterministic regardless of input order', () {
    final a = overlay('a', Duration.zero, const Duration(seconds: 2));
    final b = overlay('b', Duration.zero, const Duration(seconds: 2));
    final normal = packOverlayLanes([a, b]);
    final reversed = packOverlayLanes([b, a]);
    expect(normal.lanes, reversed.lanes);
  });
}
