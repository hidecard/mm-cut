# Changelog

All notable changes to Mm Cut are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/); versions
follow [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-15

First public test release. Editor shell + Rust core; AI models are planned
for stage 2 and are **not yet integrated** — AI panels show honest model
status and never fake a result.

### Added

- Flutter editor UI (Android + Windows first; iOS/macOS/Linux/web scaffolded):
  - Preview with 9:16 / 16:9 / 1:1 aspect presets, playhead, caption overlay
  - Timeline: select, trim start/end, split at playhead, delete, reorder
  - Caption cue editor (add/edit/delete, timing) with live SRT preview
  - Auto Caption / AI Remove / AI Voice panels with on-device model status
  - Export panel: resolution presets, no watermark, FFmpeg export plan
  - Demo project so the editor is usable immediately
  - Responsive phone + desktop, light/dark following the system
- Rust core crate `mm_cut_core` (pure std, no crates): timeline/project model,
  split/trim, caption SRT generation, FFmpeg export-plan builder,
  AI job descriptors, on-device model catalog, flutter_rust_bridge-ready
  `api.rs` surface
- Dart `CoreService` / `ModelManager` / `ExportExecutor` interfaces mirroring
  the Rust core (bridge wiring is stage 2)
- Docs: architecture, roadmap, AI models, building; README in English +
  Burmese summary; MIT license
- CI workflow: analyze/test on push; platform artifacts on version tags

### Fixed (pre-release audit)

- Export plan: multi-clip filtering moved fully into `filter_complex`
  (FFmpeg rejects `-vf` with `-filter_complex`), inputs normalized before
  concat, even dimensions forced (720p vertical is 404x720, not odd 405)
- Split clip ids stay unique on repeated splits; playhead/clip lookup
  rejects negative/NaN; SRT generation drops empty cues, clamps times and
  collapses blank lines; invalid trim/duration values are normalized
- Editor: landscape/short windows no longer overflow, timeline clips keep a
  minimum width and scroll, Play at the end restarts, trim keeps the
  playhead in range, caption cues added at the end keep real length
- CI pinned to Flutter 3.35.7 with least-privilege permissions, timeouts,
  lockfile enforcement and Rust fmt/clippy checks

### Known limitations

- No real media import yet (demo clips); no FFmpeg export execution yet
  (the export plan is generated and shown)
- AI models not yet integrated: auto caption, background removal and
  AI voice arrive in stage 2 as on-device models
- flutter_rust_bridge not yet connected; Dart mirrors the Rust logic
