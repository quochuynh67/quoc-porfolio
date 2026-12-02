import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Offset;

import '../domain/editor_template.dart';
import '../domain/video_editor_project.dart';

String encodeProject(VideoEditorProject project) => jsonEncode({
      'version': 1,
      'aspect': project.aspectRatio,
      'fitContain': project.fitContain,
      'clips': [for (final clip in project.clips) _clipToJson(clip)],
      'overlays': [for (final overlay in project.overlays) _overlay(overlay)],
      'audio': [for (final track in project.audioTracks) _audio(track)],
    });

VideoEditorProject decodeProject(String source) {
  final root = Map<String, dynamic>.from(jsonDecode(source) as Map);
  if ((root['version'] as num?)?.toInt() != 1) {
    throw const FormatException('Unsupported draft version');
  }
  return VideoEditorProject(
    aspectRatio: (root['aspect'] as num?)?.toDouble() ?? 9 / 16,
    fitContain: root['fitContain'] as bool? ?? false,
    clips: [
      for (final item in (root['clips'] as List? ?? const []))
        _clipFromJson(Map<String, dynamic>.from(item as Map)),
    ],
    overlays: [
      for (final item in (root['overlays'] as List? ?? const []))
        _overlayFromJson(Map<String, dynamic>.from(item as Map)),
    ],
    audioTracks: [
      for (final item in (root['audio'] as List? ?? const []))
        _audioFromJson(Map<String, dynamic>.from(item as Map)),
    ],
  );
}

String _b64(Uint8List bytes) => base64Encode(bytes);
Uint8List _bytes(Object? value) => base64Decode(value as String);

Map<String, dynamic>? _sprite(SpriteSpec? value) => value == null
    ? null
    : {
        'url': value.url,
        if (value.bytes != null) 'bytes': _b64(value.bytes!),
        'cols': value.cols,
        'rows': value.rows,
        'frames': value.frames,
        'fps': value.fps,
        'name': value.name,
      };

SpriteSpec? _spriteFromJson(Object? value) {
  if (value == null) return null;
  final j = Map<String, dynamic>.from(value as Map);
  return SpriteSpec(
    url: j['url'] as String?,
    bytes: j['bytes'] == null ? null : _bytes(j['bytes']),
    cols: (j['cols'] as num).toInt(),
    rows: (j['rows'] as num).toInt(),
    frames: (j['frames'] as num).toInt(),
    fps: (j['fps'] as num).toDouble(),
    name: j['name'] as String,
  );
}

Map<String, dynamic>? _fx(EditorFx? value) => value == null
    ? null
    : {
        'id': value.id,
        'name': value.name,
        'sprite': _sprite(value.sprite),
        if (value.video != null) 'video': _b64(value.video!),
      };

EditorFx? _fxFromJson(Object? value) {
  if (value == null) return null;
  final j = Map<String, dynamic>.from(value as Map);
  return EditorFx(
    id: j['id'] as String,
    name: j['name'] as String,
    sprite: _spriteFromJson(j['sprite']),
    video: j['video'] == null ? null : _bytes(j['video']),
  );
}

Map<String, dynamic> _clipToJson(EditorClip clip) => {
      'id': clip.id,
      'name': clip.name,
      'type': clip.type.name,
      'bytes': _b64(clip.bytes),
      if (clip.proxyBytes != null) 'proxy': _b64(clip.proxyBytes!),
      'duration': clip.duration.inMicroseconds,
      'transition': clip.transition.name,
      'transitionDuration': clip.transitionDuration.inMicroseconds,
      'fx': _fx(clip.fx),
      'shader': clip.shaderId,
      'trimStart': clip.trimStart.inMicroseconds,
      'sourceDuration': clip.sourceDuration?.inMicroseconds,
      'speed': clip.speed,
      'volume': clip.volume,
      'filter': filterToJson(clip.filter),
    };

EditorClip _clipFromJson(Map<String, dynamic> j) => EditorClip(
      id: j['id'] as String,
      name: j['name'] as String,
      type: EditorAssetType.values.firstWhere((v) => v.name == j['type']),
      bytes: _bytes(j['bytes']),
      proxyBytes: j['proxy'] == null ? null : _bytes(j['proxy']),
      duration: Duration(microseconds: (j['duration'] as num).toInt()),
      transition: transitionFromName(j['transition']),
      transitionDuration:
          Duration(microseconds: (j['transitionDuration'] as num).toInt()),
      fx: _fxFromJson(j['fx']),
      shaderId: j['shader'] as String?,
      trimStart: Duration(microseconds: (j['trimStart'] as num).toInt()),
      sourceDuration: j['sourceDuration'] == null
          ? null
          : Duration(microseconds: (j['sourceDuration'] as num).toInt()),
      speed: (j['speed'] as num).toDouble(),
      volume: (j['volume'] as num).toDouble(),
      filter: filterFromJson(Map<String, dynamic>.from(j['filter'] as Map)),
    );

Map<String, dynamic> _overlay(EditorOverlay overlay) => {
      ...overlayToJson(overlay),
      'id': overlay.id,
      'spriteData': _sprite(overlay.sprite),
      if (overlay.video != null) 'video': _b64(overlay.video!),
      'keyframes': [
        for (final frame in overlay.keyframes)
          {
            'time': frame.time.inMicroseconds,
            'x': frame.position.dx,
            'y': frame.position.dy,
            'scale': frame.scale,
            'rotation': frame.rotation,
          }
      ],
      'mask': overlay.mask.name,
      'chromaKeyGreen': overlay.chromaKeyGreen,
    };

EditorOverlay _overlayFromJson(Map<String, dynamic> j) {
  final base = overlayFromJson(j, id: j['id'] as String);
  return EditorOverlay(
    id: j['id'] as String,
    type: EditorOverlayType.values.firstWhere((v) => v.name == j['type']),
    label: j['label'] as String,
    start: Duration(milliseconds: (j['startMs'] as num).toInt()),
    duration: Duration(milliseconds: (j['durMs'] as num).toInt()),
    position: base?.position ?? Offset.zero,
    scale: base?.scale ?? 1,
    rotation: base?.rotation ?? 0,
    style: base?.style ?? const EditorTextStyle(),
    enter: base?.enter ?? OverlayEnter.none,
    exit: base?.exit ?? OverlayExit.none,
    loop: base?.loop ?? OverlayLoop.none,
    sprite: _spriteFromJson(j['spriteData']) ?? base?.sprite,
    video: j['video'] == null ? null : _bytes(j['video']),
    keyframes: [
      for (final item in (j['keyframes'] as List? ?? const []))
        OverlayKeyframe(
          time: Duration(microseconds: (item['time'] as num).toInt()),
          position: Offset(
              (item['x'] as num).toDouble(), (item['y'] as num).toDouble()),
          scale: (item['scale'] as num).toDouble(),
          rotation: (item['rotation'] as num).toDouble(),
        ),
    ],
    mask: OverlayMask.values.firstWhere(
      (value) => value.name == j['mask'],
      orElse: () => OverlayMask.none,
    ),
    chromaKeyGreen: j['chromaKeyGreen'] as bool? ?? false,
  );
}

Map<String, dynamic> _audio(EditorAudioTrack track) => {
      'id': track.id,
      'name': track.name,
      'bytes': _b64(track.bytes),
      'volume': track.volume,
      'fadeIn': track.fadeIn.inMicroseconds,
      'fadeOut': track.fadeOut.inMicroseconds,
      'autoDuck': track.autoDuck,
      'duckLevel': track.duckLevel,
      'voiceCleanup': track.voiceCleanup,
      'normalizeLoudness': track.normalizeLoudness,
    };

EditorAudioTrack _audioFromJson(Map<String, dynamic> j) => EditorAudioTrack(
      id: j['id'] as String,
      name: j['name'] as String,
      bytes: _bytes(j['bytes']),
      volume: (j['volume'] as num).toDouble(),
      fadeIn: Duration(microseconds: (j['fadeIn'] as num? ?? 0).toInt()),
      fadeOut: Duration(microseconds: (j['fadeOut'] as num? ?? 0).toInt()),
      autoDuck: j['autoDuck'] as bool? ?? false,
      duckLevel: (j['duckLevel'] as num? ?? .28).toDouble(),
      voiceCleanup: j['voiceCleanup'] as bool? ?? false,
      normalizeLoudness: j['normalizeLoudness'] as bool? ?? false,
    );
