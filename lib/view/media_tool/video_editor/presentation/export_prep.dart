import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../application/export_plan.dart';
import '../domain/editor_catalog.dart';
import '../domain/video_editor_project.dart';
import '../platform/video_source.dart';
import 'editor_transitions.dart';
import 'editor_visuals.dart';
import 'overlay_layer.dart';

typedef RenderProgress = void Function(String label, double fraction);

/// Frame rate of animated overlay renders (the video itself is 30 fps).
const overlayFps = 20;
const _maxFrames = 400;

/// Gives the browser a macrotask between expensive PNG encodes. `async` by
/// itself does not guarantee a paint opportunity on Flutter Web; a short
/// timer lets progress, cancel and input events run between exported frames.
Future<void> _yieldToBrowser() =>
    Future<void>.delayed(const Duration(milliseconds: 1));

/// Builds a media layer that remains valid when wrapped by RepaintBoundary.
/// Do not return Positioned here: shader export wraps each layer before it is
/// inserted into a Stack, so Positioned would receive the wrong parent data.
@visibleForTesting
Widget exportMediaFrame(ui.Image? image, {required BoxFit fit}) => ColoredBox(
      color: Colors.black,
      child: SizedBox.expand(
        child:
            image == null ? const SizedBox() : RawImage(image: image, fit: fit),
      ),
    );

/// Re-encodes any decodable image as PNG (FFmpeg-friendly).
Future<Uint8List> imageToPng(Uint8List bytes) async {
  final image = await decodeImageFromList(bytes);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

@visibleForTesting
bool overlayNeedsFrameSequence(EditorOverlay o) =>
    o.type == EditorOverlayType.sticker ||
    o.type == EditorOverlayType.sprite ||
    o.type == EditorOverlayType.particles ||
    o.type == EditorOverlayType.video ||
    o.enter != OverlayEnter.none ||
    o.exit != OverlayExit.none ||
    o.loop != OverlayLoop.none;

@visibleForTesting
int overlayExportFrameCount(Duration length) =>
    (length.inMilliseconds * overlayFps / 1000).ceil().clamp(2, _maxFrames) + 1;

/// Renders every overlay (text, stickers, sprites, particles, video overlays)
/// and sprite-effect transitions to transparent, full-canvas PNG frames at the
/// export resolution, using the same widgets as the live preview.
Future<Map<String, OverlaySequence>> renderSequences(
  BuildContext context,
  VideoEditorProject project,
  int shortSide, {
  required RenderProgress onProgress,
  required bool Function() isCancelled,
}) async {
  final (outW, outH) = exportSize(project.aspectRatio, shortSide);
  const pixelRatio = 2.0;
  final canvas = Size(outW / pixelRatio, outH / pixelRatio);
  final unit = (canvas.width / 360).clamp(.5, 2.5).toDouble();

  // Work list so progress is meaningful.
  final jobs = <_Job>[];
  for (final o in project.overlays) {
    jobs.add(_Job.overlay(
      o,
      overlayNeedsFrameSequence(o) ? overlayExportFrameCount(o.duration) : 1,
    ));
  }
  final clips = project.clips;
  for (var i = 1; i < clips.length; i++) {
    final c = clips[i];
    final window = transitionWindowFor(clips, i);
    if (c.transition != EditorTransition.none && window > Duration.zero) {
      jobs.add(_Job.transition(i, window, overlayExportFrameCount(window)));
    }
    if (c.transition == EditorTransition.fx && c.fx?.sprite != null) {
      if (window > Duration.zero) {
        jobs.add(
            _Job.fx(i, c.fx!.sprite!, window, overlayExportFrameCount(window)));
      }
    }
  }
  final totalFrames = jobs.fold<int>(0, (a, j) => a + j.frames);
  if (totalFrames == 0) return {};

  final content = ValueNotifier<Widget>(const SizedBox());
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: -canvas.width * 2 - 40,
      top: 0,
      width: canvas.width,
      height: canvas.height,
      child: Material(
        type: MaterialType.transparency,
        child: RepaintBoundary(
          key: key,
          child: ValueListenableBuilder<Widget>(
            valueListenable: content,
            builder: (_, w, __) => SizedBox(
              width: canvas.width,
              height: canvas.height,
              child: Stack(clipBehavior: Clip.hardEdge, children: [w]),
            ),
          ),
        ),
      ),
    ),
  );
  Overlay.of(context, rootOverlay: true).insert(entry);

  Future<Uint8List> capture({bool settle = false}) async {
    await WidgetsBinding.instance.endOfFrame;
    if (settle) {
      // Fonts and network images need a moment on the first frame.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await WidgetsBinding.instance.endOfFrame;
    }
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  final result = <String, OverlaySequence>{};
  final clipSources = <String, VideoSource>{};
  final stillFrames = <String, ui.Image>{};

  Future<ui.Image?> frameFor(EditorClip clip, Duration time) async {
    if (clip.type == EditorAssetType.image) {
      final cached = stillFrames[clip.id];
      if (cached != null) return cached;
      final image = await decodeImageFromList(clip.bytes);
      stillFrames[clip.id] = image;
      return image;
    }
    var source = clipSources[clip.id];
    if (source == null) {
      source = VideoSource.create(clip.bytes);
      await source.init();
      clipSources[clip.id] = source;
    }
    await source.seekTo(time);
    return source.grabFrame(force: true);
  }

  Widget mediaFrame(ui.Image? image) => exportMediaFrame(
        image,
        fit: project.fitContain ? BoxFit.contain : BoxFit.cover,
      );

  var done = 0;
  void tick(String label) {
    onProgress(label, totalFrames == 0 ? 0 : done / totalFrames);
  }

  try {
    for (final job in jobs) {
      if (isCancelled()) break;
      final frames = <Uint8List>[];

      if (job.transitionIndex != null) {
        final index = job.transitionIndex!;
        final incoming = clips[index];
        final outgoing = clips[index - 1];
        for (var k = 0; k < job.frames; k++) {
          if (isCancelled()) break;
          final p = job.frames <= 1 ? 0.0 : k / (job.frames - 1);
          final times = transitionFrameTimes(outgoing, incoming, job.window, p);
          final frameA = await frameFor(outgoing, times.outgoing);
          final frameB = await frameFor(incoming, times.incoming);
          final ownsA = outgoing.type == EditorAssetType.video;
          final ownsB = incoming.type == EditorAssetType.video;
          try {
            // A fresh shader state is required for every exported frame.
            // staticContent captures once by design, so reusing the state
            // would keep the first pair of video textures for the whole
            // transition even though progress continues to change.
            content.value = KeyedSubtree(
              key: ValueKey('transition-$index-$k'),
              child: buildTransitionFrame(
                type: incoming.transition,
                t: p,
                outgoing: mediaFrame(frameA),
                incoming: mediaFrame(frameB),
                shaderId: incoming.shaderId,
                staticContent: true,
              ),
            );
            frames.add(await capture(
              settle: k == 0 || incoming.transition.isShader,
            ));
          } finally {
            if (ownsA) frameA?.dispose();
            if (ownsB && !identical(frameA, frameB)) frameB?.dispose();
          }
          done++;
          tick('Rendering transition $index: ${incoming.transition.label} '
              '· ${k + 1}/${job.frames}');
          await _yieldToBrowser();
        }
        if (frames.isNotEmpty && !isCancelled()) {
          result['transition:$index'] = OverlaySequence(frames, overlayFps);
        }
        continue;
      }

      if (job.fxSprite != null) {
        final spec = job.fxSprite!;
        await SpriteImageCache.load(spec);
        for (var k = 0; k < job.frames; k++) {
          if (isCancelled()) break;
          final p = job.frames <= 1 ? 0.0 : k / (job.frames - 1);
          final envelope = (1 - (2 * p - 1).abs()).clamp(0.0, 1.0) * 1.4;
          content.value = Positioned.fill(
            child: Opacity(
              opacity: envelope.clamp(0.0, 1.0),
              child: SpriteView(
                spec: spec,
                time: Duration(
                    microseconds:
                        (spec.loopDuration.inMicroseconds * p).round()),
              ),
            ),
          );
          frames.add(await capture(settle: k == 0));
          done++;
          tick('Rendering transition effect ${job.index} '
              '· ${k + 1}/${job.frames}');
          await _yieldToBrowser();
        }
        result['fx:${job.index}'] = OverlaySequence(frames, overlayFps);
        continue;
      }

      final o = job.overlay!;
      final label = '${o.type.name} "${o.label}"';
      if (o.type == EditorOverlayType.sprite && o.sprite != null) {
        await SpriteImageCache.load(o.sprite!);
      }

      VideoSource? source;
      _StickerFrames? stickerFrames;
      if (o.type == EditorOverlayType.sticker) {
        stickerFrames = await _loadStickerFrames(
          EditorSticker(o.label, '').animatedUrl,
          targetWidth: (76 * unit * pixelRatio).round().clamp(64, 320),
        );
      }
      if (o.type == EditorOverlayType.video && o.video != null) {
        source = VideoSource.create(o.video!);
        try {
          await source.init();
        } catch (_) {
          source.dispose();
          source = null;
          done += job.frames;
          continue; // skipped; the plan reports it
        }
      }

      for (var k = 0; k < job.frames; k++) {
        if (isCancelled()) break;
        final animated = job.frames > 1;
        final position = animated
            ? o.start + Duration(microseconds: k * 1000000 ~/ overlayFps)
            : o.start;
        ui.Image? frame;
        if (source != null) {
          final dur = source.duration.inMicroseconds;
          final local = (position - o.start).inMicroseconds;
          await source
              .seekTo(Duration(microseconds: dur == 0 ? 0 : local % dur));
          frame = await source.grabFrame(force: true);
        }
        content.value = KeyedSubtree(
          key: ValueKey('overlay-${o.id}-$k'),
          child: OverlayLayer(
            overlay: o,
            canvas: canvas,
            unit: unit,
            position: position,
            playing: animated,
            videoFrame: frame,
            stickerFrame: stickerFrames?.at(position - o.start),
            staticSticker: stickerFrames == null,
          ),
        );
        frames.add(await capture(settle: k == 0));
        frame?.dispose();
        done++;
        tick('Rendering $label · ${k + 1}/${job.frames}');
        await _yieldToBrowser();
      }
      source?.dispose();
      stickerFrames?.dispose();
      if (frames.isNotEmpty && !isCancelled()) {
        result[o.id] = OverlaySequence(frames, overlayFps);
      }
    }
  } finally {
    entry.remove();
    content.dispose();
    for (final source in clipSources.values) {
      source.dispose();
    }
    for (final image in stillFrames.values) {
      image.dispose();
    }
  }
  return result;
}

class _StickerFrames {
  _StickerFrames(this.images, this.ends, this.total);

  final List<ui.Image> images;
  final List<Duration> ends;
  final Duration total;

  ui.Image at(Duration local) {
    if (images.length == 1 || total <= Duration.zero) return images.first;
    final micros = local.inMicroseconds.remainder(total.inMicroseconds);
    final time = Duration(microseconds: micros);
    final index = ends.indexWhere((end) => time < end);
    return images[index < 0 ? images.length - 1 : index];
  }

  void dispose() {
    for (final image in images) {
      image.dispose();
    }
  }
}

Future<_StickerFrames?> _loadStickerFrames(
  String url, {
  required int targetWidth,
}) async {
  ui.Codec? codec;
  try {
    final data = await NetworkAssetBundle(Uri.parse(url)).load(url);
    codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      targetWidth: targetWidth,
    );
    final count = codec.frameCount.clamp(1, 180);
    final images = <ui.Image>[];
    final ends = <Duration>[];
    var elapsed = Duration.zero;
    for (var i = 0; i < count; i++) {
      final frame = await codec.getNextFrame();
      final duration = frame.duration <= Duration.zero
          ? const Duration(milliseconds: 80)
          : frame.duration;
      elapsed += duration;
      images.add(frame.image);
      ends.add(elapsed);
    }
    return _StickerFrames(images, ends, elapsed);
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
  }
}

class _Job {
  _Job.overlay(EditorOverlay this.overlay, this.frames)
      : fxSprite = null,
        transitionIndex = null,
        index = 0,
        window = Duration.zero;
  _Job.fx(this.index, SpriteSpec this.fxSprite, this.window, this.frames)
      : overlay = null,
        transitionIndex = null;
  _Job.transition(this.transitionIndex, this.window, this.frames)
      : overlay = null,
        fxSprite = null,
        index = transitionIndex!;

  final EditorOverlay? overlay;
  final SpriteSpec? fxSprite;
  final int? transitionIndex;
  final int index;
  final Duration window;
  final int frames;
}
