# Changelog

All notable changes to Mm Cut are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/); versions
follow [Semantic Versioning](https://semver.org/).

## [Unreleased] — 0.1.12 in preparation

### Added

- Nara Mini TTS inference wired in `mm-cut-tts` (ort feature):
  reads the `.nara` package (encoder/decoder ONNX + voice.json),
  phoneme-vocab tokenization, length-bucketed style selection,
  encoder → duration expansion → decoder → real 24 kHz WAV.
  Honest blocker: raw Burmese script needs Nara's G2P frontend
  (pronunciation rules + lexicon), which is not inside the package
  and not ported yet — the runner refuses it with that exact reason
  instead of guessing. Synthesis smoke not yet run.

- In-app background-removal execution end-to-end (`ai_jobs.dart`):
  FFmpeg frame extraction → `mm-cut-matting` ONNX sidecar with the
  installed u2netp model → FFmpeg alpha composite (transparent
  ProRes 4444 `.mov` / blurred MP4 / solid-color MP4) → output
  verified non-empty and the selected timeline clip replaced with
  the composited file. Progress stages + Cancel (kills the running
  FFmpeg/sidecar process). Blockers now also require FFmpeg, with
  the exact env var to set; nothing is fabricated when a piece is
  missing.
- Auto-caption execution fixed end-to-end: Generate now actually
  runs FFmpeg 16 kHz mono WAV extraction over the timeline trims
  before whisper-cli transcription (previously it transcribed a
  WAV path nothing had written). Progress + Cancel included.
- Honest status: orchestration is unit-tested with fake process
  runners (extract/matte/composite order, failure surfacing, empty
  output refusal); a real matting smoke still depends on the ort
  sidecar build proving out in CI / locally.
- Version aligned at 0.1.12 (app + Rust crate + ONNX runner crate).

## [0.1.10]

### Added

- Release packaging for every desktop platform: Windows Inno Setup
  installer `mm-cut-windows-<tag>-setup.exe` (portable zip kept;
  `mm_cut.exe` needs its DLLs/`data/` beside it), macOS
  `mm-cut-macos-<tag>.dmg` via `hdiutil` (app + Applications symlink,
  zip kept, still unsigned), and Linux `mm-cut-linux-<tag>.deb` via
  `dpkg-deb` (bundle in `/usr/lib/mm-cut`, `/usr/bin/mm-cut` wrapper,
  desktop entry + icon, version from the tag; tar.gz kept). Android
  APK and web zip unchanged. All assets renamed with the tag and
  covered by `SHA256SUMS` in `release-assets`.

- Real ONNX matting inference in `mm-cut-matting` (behind the opt-in
  `ort` feature): loads the pinned u2netp model, reads PNG frames,
  applies U²-Net reference preprocessing (320x320, divide by image
  max, ImageNet mean/std), runs the fused mask output, min-max
  rescales, and writes same-named grayscale matte PNGs at frame
  size for the FFmpeg `alphamerge` composite plans. PNG I/O via the
  `png` crate (MIT/Apache-2.0), also behind the feature; the
  default build stays pure-std and refuses honestly.
- CI `build-onnx-runner` job: builds `mm-cut-matting` with the
  `ort` feature on Windows/Linux/macOS release tags and attaches
  `mm-cut-onnx-<os>-<tag>.zip` (`sidecars/mm-cut-matting` + any
  ONNX Runtime shared library) to the release.
- Honest status: the ort build/smoke was **not** completed in the
  dev VM this stage (build timed out awaiting approval while
  compiling dependencies; `cargo fetch` of ort/png succeeded), so
  matting inference is wired but not yet smoke-verified — first CI
  tag run and a local mask-stats smoke still have to prove it. No
  matte output is claimed.
- Version aligned at 0.1.10 (app + Rust crate + ONNX runner crate).

### Fixed

- v0.1.9 tag CI: every platform job passed and 12 release assets
  attached (APK, setup.exe, DMG, DEB, zips, sidecars, SHA256SUMS),
  but the three ONNX sidecar jobs failed to compile: CI resolved
  ort 2.0.0-rc.13 and compiled a stale `matting.rs`
  (`Session::builder()` without `&Environment`, unnamed
  `ort::inputs!`), while the repo pins ort `=2.0.0-rc.15` and the
  current code already uses the rc.15 API. The runner now also
  reads the model's first input name from the session instead of
  assuming one. Honest status: the ort-feature build still has not
  completed in the dev VM (approval timed out while compiling
  ort-sys), so this fix is verified against the rc.15 crate source
  in the local registry cache, not by a finished local build; the
  v0.1.10 tag CI run is the proof. No ONNX runner asset existed on
  v0.1.9.

- CI ONNX runner test step no longer passes `--offline` to
  `cargo test`: cargo still has to resolve the optional `ort`
  dependency from the crates.io index even without the feature,
  so the v0.1.8 tag run failed in that step (Flutter and Rust
  core steps passed) and no platform assets were attached.

## [0.1.7] — in preparation (previous unreleased)

### Added

- Unified sidecar locator (`lib/core/sidecar.dart` + Rust mirror):
  FFmpeg, ffprobe, whisper-cli, mm-cut-matting and mm-cut-tts are all
  found the same way — user path, per-tool env override
  (`MM_CUT_FFMPEG`, `MM_CUT_WHISPER_CLI`, `MM_CUT_MATTING_RUNNER`,
  `MM_CUT_TTS_RUNNER`, …), `MM_CUT_SIDECAR_DIR`, bundled `sidecars/`
  folder next to the executable (legacy `ffmpeg/` still checked),
  then PATH. Caption/remove/voice panels now wire the real
  process-backed runner automatically when its sidecar is located,
  and name the exact env var when it is not. Verified with a real
  whisper-cli + pinned ggml-base transcription through the locator.
- CI `build-sidecars` job: builds whisper.cpp **v1.9.6** (MIT,
  pinned tag, static CPU build) on Windows/Linux/macOS release tags
  and attaches `mm-cut-sidecars-<os>-<tag>.zip` (`sidecars/whisper-cli`
  + license) to the release. First tag run still has to prove it;
  Android sidecars need the jniLibs route and are documented as
  deferred in docs/sidecars.md.
- ONNX runner crate skeleton (`tools/mm-cut-onnx-runner/`):
  `mm-cut-matting` / `mm-cut-tts` binaries with the exact argument
  shapes the Dart core builds, pure-std u2netp resize/normalize/mask
  math and WAV writing (unit-tested), inference behind an opt-in
  `ort` feature (pinned `=2.0.0-rc.15`, still pre-release) — builds
  without it refuse honestly instead of faking AI output. Decision
  vs sherpa-onnx prebuilt documented in docs/sidecars.md.
- Timeline thumbnails + waveform UI: clip cards show a real FFmpeg
  frame and the selected clip shows its waveform when FFmpeg is
  located (cached per clip/trim); demo clips / missing FFmpeg show
  an honest placeholder.
- Version aligned at 0.1.7 (app + Rust crate + ONNX runner crate).

## [0.1.6] — in preparation (previous unreleased)

### Added

- Nara Mini v1 Burmese voice pinned and installable: Shoon voice
  package `nara-mini-1-shoon.nara` (Kokoro-based ONNX, Apache-2.0)
  from the official Hugging Face repo, verified firsthand
  2026-12-15 — 173,121,142 bytes, SHA-256
  `e31d74e809b4129d976c261105a8f9faa7c4cf772738c66f34d0e9cd0e978ce4`
  matching upstream SHA256SUMS, LICENSE/NOTICE read (attribution to
  Nara contributors / Kokoro / VoxCPM2 must be preserved). The other
  three Nara voices are catalogued unpinned until each is verified;
  Meta MMS-TTS stays CC BY-NC non-commercial, never the default. No
  official Burmese Piper voice exists (checked).
- AI-voice groundwork: Burmese text normalization, sentence
  splitting, TTS runner abstraction (process-backed + honest
  unavailable), voice-WAV → timeline clip with probed duration, and
  a text + voice-picker panel gated on model installed + runner
  available with the exact blocker shown. No cloud TTS endpoint is
  used. Synthesis smoke test was **not** run — no ONNX TTS runner in
  the dev VM — and the sidecar is not bundled yet, so in-app
  synthesis stays honestly disabled until packaging.
- Version aligned at 0.1.6 (app + Rust crate).

## [0.1.5] — in preparation (previous unreleased)

### Added

- u2netp background-matting model pinned and installable:
  `u2netp.onnx` (U²-Net portable, ONNX) from the rembg release host,
  verified firsthand 2026-12-15 — 4,574,861 bytes, SHA-256
  `309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8`,
  U-2-Net Apache-2.0 / rembg MIT licenses read firsthand. Install in
  the AI Remove panel really downloads/verifies/caches it on native.
- Background-removal groundwork: FFmpeg frame-extraction plan, ONNX
  matting runner abstraction (process-backed + honest unavailable),
  alpha-composite plan (transparent ProRes 4444 / blurred / solid
  color), background-style picker and a Remove button gated on model
  installed + runner available, with the exact blocker shown.
  Matting smoke test was **not** run — no onnxruntime in the dev VM
  or its local package cache — and the ONNX sidecar is not bundled
  yet, so in-app removal stays honestly disabled until packaging.
- Version aligned at 0.1.5 (app + Rust crate).

## [0.1.4] — in preparation (previous unreleased)

### Added

- Whisper base model pinned and installable: `ggml-base.bin`
  (multilingual, Burmese + English) from the official whisper.cpp
  HuggingFace host, verified firsthand 2026-12-15 — 147,951,465
  bytes, SHA-256
  `60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe`,
  MIT license. The model manager now downloads/verifies/caches it for
  real on native platforms (web preview stays honestly unavailable).
- Auto-caption groundwork: FFmpeg 16 kHz mono WAV extraction plan,
  whisper.cpp runner abstraction (process-backed + honest unavailable),
  whisper JSON → caption cue parsing, language picker
  (Auto/Burmese/English) and a Generate button gated on model
  installed + runner available, with the exact blocker shown.
  Smoke-verified in the dev VM: whisper.cpp built from source
  transcribed its JFK sample correctly with the pinned model
  (English; Burmese speech not yet smoke-tested). The whisper
  sidecar binary is not bundled yet, so in-app transcription stays
  honestly disabled until packaging lands.
- Version aligned at 0.1.4 (app + Rust crate).

## [0.1.3] — in preparation (previous unreleased)

### Added

- FFmpeg export execution (native): the core-generated plan runs as a
  real process with `-progress` streaming, cancellation, output-file
  verification and honest missing-binary guidance. Binary lookup order:
  user path → `MM_CUT_FFMPEG`/`MM_CUT_FFPROBE` env → bundled sidecar
  next to the executable → PATH. No FFmpeg binary is bundled yet — the
  LGPL-vs-GPL build choice (libx264 makes combined builds GPL) is
  documented in docs/building.md and must be decided before shipping
  one. Web export stays honestly unavailable.
- ffprobe duration probing for MKV/WebM/MP3/etc. when ffprobe is
  installed (built-in MP4/MOV/WAV container parser still runs first).
  Durations are never fabricated.
- Thumbnail/waveform extraction layer (command builders + executor,
  verified output); timeline UI wiring remains.
- Real FFmpeg smoke test (lavfi media → core plan → executor → ffprobe
  verify) that runs when ffmpeg/ffprobe are installed and skips
  honestly when they are not.
- Version aligned at 0.1.3 (app + Rust crate).

## [0.1.2] — in preparation (previous unreleased)

Stage 2 continues. Still no AI inference and no faked results. Native
platform builds (cargokit) are verified by CI on release tags; the
development VM has no Android SDK/CMake, so Android/Windows/Linux/macOS
native linking is CI-verified, not locally verified.

### Added

- Cargokit native linking: `rust_builder/` FFI plugin (generated by
  `flutter_rust_bridge_codegen integrate`, demo overlay discarded)
  compiles/links `rust_core` in Android/iOS/Linux/macOS/Windows builds.
  CI platform jobs install the Rust toolchain; new macOS build job on
  version tags (unsigned). Web still uses the Dart fallback (no wasm yet).
- Bridge-backed core service: when `RustLib.init()` + a real
  `core_version()` round-trip succeed, split / SRT / export-plan /
  total-duration / trim-window calls route through the generated
  bindings (`BridgeCoreService` + `GeneratedRustBridgeAdapter`); any
  bridge failure drops the adapter and falls back to the Dart core
  without crashing. Export panel shows which core is active. Routing
  and fallback are proven by fake-adapter tests.
- Real media import: `file_picker` 11.0.3 (pinned) Import button;
  duration probed from real MP4/MOV `mvhd` and WAV `fmt `/`data`
  metadata (seeking file probe on native, bytes probe on web). Unknown
  containers (MKV/WebM/MP3/…) block the import with a clear message —
  durations are never fabricated. Parser + import widget tests included.
- Version aligned at 0.1.2 (app + Rust crate).

### Fixed

- Timeline toolbar buttons scroll horizontally instead of overflowing
  on narrow phones after adding the Import button.

- flutter_rust_bridge wiring step 1: 2.11.1 pinned on both sides,
  bindings generated from `rust_core/src/api.rs` and committed
  (`lib/src/rust/`, `rust_core/src/frb_generated.rs`), guarded
  `RustLib.init()` at startup with honest Dart fallback. Native library
  linking (cargokit) + web wasm remain; see docs/architecture.md.
- Model manager core (Dart + Rust mirror): download → SHA-256 verify →
  cache state machine (`notInstalled/downloading/verifying/installed/failed`),
  progress + failure reporting, cache layout `models/<id>/<file>`, delete.
  SHA-256 implemented in pure Dart and pure Rust (no new dependencies),
  pinned by NIST known-answer tests. Catalog entries gain
  `downloadUrl`/`sha256`/`sizeBytes` fields; install stays disabled until
  a real source is pinned per model. AI panels now list each catalog
  model with real manager state, size and license.
- Native model boundaries: HTTPS downloader + on-disk cache storage
  (`lib/core/model_manager_io.dart`, atomic `.part` writes).
- Media import preparation: `MediaSource`/`MediaPicker`/`MediaProbe`
  interfaces and a clip factory that refuses unknown durations instead
  of fabricating them.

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
