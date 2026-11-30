# Quốc Media Studio roadmap

## Product direction

Build a private, browser-first editor for short social videos. Editing and
preview stay local; users can start quickly without an account. The product
should be honest about browser memory limits and offer a desktop/server render
path only when a project exceeds them.

## P0 — Reliability and editing flow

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

## P1 — Features that make users return

- IndexedDB draft autosave with recovery after refresh/crash. Store media as
  blobs, project JSON separately, and show storage usage plus a clear delete
  action.
- Proxy workflow: generate 360p/540p editing proxies, retain original media
  for final export, and expose Preview quality: Auto / Performance / Full.
- Audio waveform, snapping, fades, ducking, voice cleanup and loudness targets.
- Captions: import SRT/VTT, edit cue timing, reusable styles, karaoke highlight,
  and safe-zone checks for TikTok/Reels.
- Crop/transform keyframes, picture-in-picture, masks and background removal.
- Brand kit: fonts, colours, logos, lower thirds and one-click project presets.

## P2 — Differentiation

- AI-assisted rough cut from transcript, silence removal and highlight ranking.
- Scene/beat detection with suggested cuts and transition placement.
- Shared template links containing layout/config only—never private media.
- Batch/platform exports (16:9, 9:16, 1:1) from a single timeline.
- Optional render worker/backend for long 1080p/4K jobs, with resumable uploads
  and a visible privacy choice. Keep local WASM export as the default.

## Architecture plan

1. Keep domain models independent from Flutter widgets.
2. Put timeline math, validation and export planning in pure application code
   with unit tests.
3. Hide browser media, IndexedDB, Web Workers and FFmpeg behind platform ports.
4. Use a render graph: source -> trim/speed -> visual filters -> transition ->
   overlays -> audio mix -> encode. Cache nodes by content hash.
5. Move CPU-heavy demux/proxy/export work to Web Workers where the selected
   FFmpeg core supports it. UI progress must come from structured events.

## Success metrics

- First preview starts in under 2 seconds for a normal phone clip.
- Play/pause interaction responds within 100 ms.
- Preview drops fewer than 5% frames on a typical laptop at proxy quality.
- Export progress updates at least every 500 ms and can always be cancelled.
- A recovered draft is available after refresh without re-importing media.
