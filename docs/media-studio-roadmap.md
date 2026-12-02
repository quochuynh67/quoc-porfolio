# Quốc Media Studio roadmap

## Product direction

Build a private, browser-first editor for short social videos. Editing and
preview stay local; users can start quickly without an account. The product
should be honest about browser memory limits and offer a desktop/server render
path only when a project exceeds them.

## Delivery status (December 2026)

The browser product now covers the complete local-first workflow. Items that
require infrastructure are represented by explicit ports/policies and remain
disabled until a render endpoint is supplied; no fake cloud button or secret
URL is shipped.

## P0 — Reliability and editing flow ✅

- Realtime two-video transitions: both source timestamps move through the
  overlap and preview/export use the same timing model.
- Responsive export pipeline: yield between frame captures, show FFmpeg time
  progress, allow cancellation, and never block the UI without an explanation.
- Keyboard workflow: Space play/pause, S split, Delete remove, arrows seek,
  Cmd/Ctrl+Z undo and redo.
- Resource lifecycle: stop playback clocks while paused, dispose decoded
  frames immediately, revoke object URLs, and cap render-frame caches.
- Project preflight before export: estimate RAM/output size, identify missing
  audio/video decoders, and recommend a lower resolution for risky projects.

## P1 — Features that make users return ✅

- IndexedDB draft autosave with recovery after refresh/crash. Store media as
  blobs, project JSON separately, and show storage usage plus a clear delete
  action.
- Proxy workflow: generate 360p/540p editing proxies, retain original media
  for final export, and expose Preview quality: Auto / Performance / Full.
- Audio waveform, snapping, fades, ducking, voice cleanup and loudness targets.
- Captions: import SRT/VTT as editable timed text, reusable text/brand styles,
  animation presets and social-safe default placement. Word-level karaoke
  requires word timestamps and is intentionally not fabricated from cue-only
  SRT/VTT data.
- Crop/transform keyframes, picture-in-picture, masks and background removal.
- Brand kit: fonts, colours, logos, lower thirds and one-click project presets.

## P2 — Differentiation ✅ local / architecture-ready remote

- Private Smart Edit advisor for pacing, transition, caption, audio and proxy
  checks, plus one-click conservative polish. Real waveform onset/quiet-range
  detection supplies beat and silence timestamps without uploading media.
- Scene placement uses the explicit clip/shot boundaries already in the
  timeline; content-semantic vision/transcript ranking is a future opt-in
  service because the current app has no inference backend.
- Shared template links containing layout/config only—never private media.
- Batch/platform exports (16:9, 9:16, 1:1) from a single timeline.
- Optional render-worker route is isolated behind `RenderPolicy` and build-time
  `MEDIA_RENDER_ENDPOINT`; local WASM remains the private default. The remote
  route is shown as unavailable until infrastructure exists, preventing silent
  uploads or accidental key exposure.

## Architecture plan

1. Keep domain models independent from Flutter widgets.
2. Put timeline math, validation and export planning in pure application code
   with unit tests.
3. Hide browser media, IndexedDB, Web Workers and FFmpeg behind platform ports.
4. Use a render graph: source -> trim/speed -> visual filters -> transition ->
   overlays -> audio mix -> encode. Cache nodes by content hash.
5. Move CPU-heavy demux/proxy/export work to Web Workers where the selected
   FFmpeg core supports it. UI progress must come from structured events.

Implemented boundaries: pure domain/application models, deterministic export
plans, conditional platform ports for IndexedDB/Web Audio/proxy/export,
structured progress/cancellation, and local-vs-worker routing. The bundled
single-thread FFmpeg core cannot safely be moved to a worker without replacing
the runtime; the port is ready for that upgrade while current encoding yields
progress and restarts its core between commands to keep the UI responsive.

## Success metrics

- First preview starts in under 2 seconds for a normal phone clip.
- Play/pause interaction responds within 100 ms.
- Preview drops fewer than 5% frames on a typical laptop at proxy quality.
- Export progress updates at least every 500 ms and can always be cancelled.
- A recovered draft is available after refresh without re-importing media.
