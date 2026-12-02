import '../domain/video_editor_project.dart';

class OverlayLaneLayout {
  const OverlayLaneLayout({
    required this.lanes,
    required this.textLaneCount,
    required this.stickerLaneCount,
  });

  final Map<String, int> lanes;
  final int textLaneCount;
  final int stickerLaneCount;

  int laneOf(EditorOverlay overlay) => lanes[overlay.id] ?? 0;
}

/// Packs overlapping overlays into the first free vertical lane.
/// Text and visual overlays are packed independently.
OverlayLaneLayout packOverlayLanes(Iterable<EditorOverlay> overlays) {
  final text = overlays
      .where((overlay) => overlay.type == EditorOverlayType.text)
      .toList();
  final visual = overlays
      .where((overlay) => overlay.type != EditorOverlayType.text)
      .toList();
  final lanes = <String, int>{};

  int pack(List<EditorOverlay> items) {
    items.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      if (byStart != 0) return byStart;
      final byDuration = b.duration.compareTo(a.duration);
      if (byDuration != 0) return byDuration;
      return a.id.compareTo(b.id);
    });
    final laneEnds = <Duration>[];
    for (final item in items) {
      var lane = laneEnds.indexWhere((end) => end <= item.start);
      if (lane < 0) {
        lane = laneEnds.length;
        laneEnds.add(item.end);
      } else {
        laneEnds[lane] = item.end;
      }
      lanes[item.id] = lane;
    }
    return laneEnds.isEmpty ? 1 : laneEnds.length;
  }

  return OverlayLaneLayout(
    lanes: lanes,
    textLaneCount: pack(text),
    stickerLaneCount: pack(visual),
  );
}
