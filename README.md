# Mm Cut

**A free, cross-platform video editor with on-device AI — no API, no watermark, no Pro paywall.**

Mm Cut is a CapCut-style editor built with **Flutter (UI) + Rust (core engine)**.
The features other editors lock behind a subscription — **auto captions,
AI background removal, and AI voice** — are designed to run **entirely on your
device** with open models: no API key, no per-use fee, no upload, works offline
after a one-time model download.

> **Status: v0.8.0 — UI/UX responsive refresh (CapCut-like home hero → templates → projects, project-name top bar with undo/redo + labelled Export, decluttered phone timeline/panels, export summary CTA, 320px-verified breakpoints); v0.7.0 — export quality (2160/4K-height tier by actual dims, 24/30/60 fps, auto bitrate) + SRT paste import + audio EQ/loudnorm + PIP overlay + chroma/mask background compositing; v0.6.0 — MSIX PNG-logo fix + chroma key/mask shapes/keyframe easing/caption cleanup (voice clone not faked); v0.5.0 — effects/templates expanded (12 filters grouped+searchable, 9 transitions, pan/pulse, 12 templates) + one-tap update download + experimental self-signed MSIX; v0.4.1 — cargo fmt fix (v0.4.0 CI fmt check failed, no binaries published); v0.4.0 — UI/UX audit (Burmese line-height, 48px targets) + freecoco karaoke word timing + iOS unsigned CI; earlier: app auto-update check (GitHub latest release banner + platform download link, disable-able, offline fail-silent) + model update check (SHA-256 re-verify, re-download stale) + blended transition preview (fade/dissolve/slide blend in preview, export xfade timing) + multi-track preview audio (music + voice audible in preview, playhead-synced,
> ducking approximated) + Windows/Linux decoded preview (media_kit) + English AI voice (Piper LJ Speech, public domain,
> CMUdict phonemization) + AI voice speed/pitch controls on the v0.2.4 UI/UX redesign (design system,
> grouped Edit/Text/Audio/AI/Export tools, home search/sort,
> timeline zoom) on top of editor + Rust core +
> native bridge + real media import + FFmpeg export.** The timeline editor,
> caption editing, cargokit native linking of the Rust core
> (Android/iOS/Linux/macOS/Windows), MP4/MOV/WAV import with real
> duration probing and real FFmpeg export execution are in place; native
> platform builds are verified by CI on release tags. Caption models
> are pinned and installable (verified download + SHA-256), including
> freecoco Burmese ASR (recommended for Burmese, CER 1.50% on real
> human speech in the Mm Speech M0 spike) plus Whisper models for
> English/multilingual, and
> the unified sidecar locator enables each AI panel automatically
> when its runner binary is present (CI builds the pinned
> whisper.cpp sidecar for desktop on release tags; ONNX matting/TTS
> matting inference is wired behind the `ort` feature, awaiting first CI build + smoke verification) —
> the app never fakes an AI result. See
> [docs/sidecars.md](docs/sidecars.md).
> See [CHANGELOG.md](CHANGELOG.md) and [docs/roadmap.md](docs/roadmap.md).

## မြန်မာအကျဉ်းချုပ် (Burmese summary)

Mm Cut က CapCut လို video edit လုပ်လို့ရတဲ့ **အခမဲ့** tool ပါ။ CapCut Pro ဝယ်မှ
ရတဲ့ **auto caption, AI background remove, AI voice** တွေကို **API မလိုဘဲ**
ဖုန်း/computer ထဲမှာပဲ AI model run ပြီး free ရအောင် လုပ်နေတာပါ။ Watermark
လည်း မပါဘူး။ Flutter UI + Rust core နဲ့ Android, Windows အရင်၊ နောက်မှ
iOS, macOS, Linux ရမယ်။ v0.1.0 က editor အခြေခံနဲ့ Rust core ပြီးပြီ၊
AI model တွေ ချိတ်တာက နောက်အဆင့် (stage 2) ပါ။

## Features

### Working now

- One-tap AI pack install (freecoco captions + u2netp + Nara
  Shoon, ~207 MB once, then offline), Diagnostics screen that
  really runs each sidecar and copies a bug-report text, and a
  Burmese help sheet on first launch
- Home screen: big New-project hero, 12 one-tap templates in a
  horizontal rail, then projects list/grid with search + sort
  (thumbnail + duration badge, rename, delete), AI pack and
  update settings below (TikTok Captions,
  YouTube Vlog, Square Promo, Karaoke, Cinematic, Photo
  Slideshow) setting aspect/captions/look + bundled music;
  projects autosave into the library
- Timeline editor: selectable clips, trim start/end, split at playhead,
  delete, reorder (move left/right), add clip
- Clip effects applied on export: speed 0.25x-4x, volume/mute,
  filter presets (Vivid/Warm/Cool/Mono), fade in/out, burned-in text
  overlay, frame fill Fit (pad) / Fill (crop)
- Preview with aspect-ratio presets (9:16, 16:9, 1:1), playhead + playback
  of the timeline position, and a frame that approximates export:
  photo image / video thumbnail, rotate/flip, filter, fade opacity,
  text overlay, caption at the playhead (speed/volume/reverse show
  as badges; no decoded video playback yet)
- Caption cue editor: add / edit / delete cues with timing, live SRT preview,
  caption style presets (Classic / Large yellow / Top white / Center cyan)
  for preview + burn-in, silence auto-cut (FFmpeg silencedetect suggestion,
  apply splits out silent parts), per-clip noise reduction (afftdn) and
  zoom in/out animation preset (zoompan)
- Export panel: resolution presets, **no watermark ever**, the full
  FFmpeg export plan generated by the core, and real export execution
  on native platforms (progress + cancel) using your installed FFmpeg —
  no binary is bundled yet (licensing choice in docs/building.md);
  web export is honestly unavailable
- AI tool panels (Auto Caption / AI Remove / AI Voice) with honest
  on-device model status and the planned local engine for each
- Model manager core: download → SHA-256 verify → cache state machine
  (Dart + Rust, known-answer tested); install buttons enable only when a
  model's real download URL + checksum are pinned in the catalog
- Responsive phone + tablet + desktop layout (320px compact to
  wide desktop, bottom tool bar on phones, tool rail + side
  panel on desktop), light/dark, >=48px touch targets
- Rust core crate (`rust_core/`): timeline model, split/trim, caption SRT,
  export-plan builder, AI job + model catalog — pure std, unit-tested
- Real media import: pick a video file (file_picker); duration is probed
  from real MP4/MOV `mvhd` / WAV metadata and the clip joins the timeline.
  Unknown containers are blocked with a clear message — durations are
  never guessed (MKV/WebM/MP3 probing arrives with the FFmpeg stage)
- Rust core linked natively via cargokit (`rust_builder/`) on
  Android/iOS/Linux/macOS/Windows; split/SRT/export-plan/core-version
  calls route through flutter_rust_bridge when the library loads, with
  an honest Dart fallback on web/tests/missing library (the Export panel
  shows which core is active)
- Demo project included so the editor is usable immediately

### Planned (stage 2+, see roadmap)

- Auto captions on-device: Whisper / sherpa-onnx (Burmese + English),
  editable word-timed captions
- AI background removal on-device: MediaPipe / ONNX matting, replace with
  color / image / blur
- AI voice on-device: offline Burmese TTS — all four Nara Mini v1
  voices (Shoon, Thazin, Ko Banyar, Htet Myat; Apache-2.0) pinned
  + installable, each download/SHA-256 verified
- Bundled FFmpeg export execution (plan generation already works)
- Thumbnails + waveform, photo/audio import, MKV/WebM/MP3 probing
- Web wasm build of the Rust core (web uses the Dart fallback today)
- Free keyframes (scale/position/opacity), multi-track audio
  and the bundled procedural music library landed in v0.1.23-v0.1.25
- Voiceover recording (Android mic → WAV voice track at the
  playhead), music auto-ducking under voice/captions in export,
  and beat markers with snap-split landed in v0.1.37

## Architecture

```mermaid
flowchart LR
    UI["Flutter UI<br/>Android · Windows · iOS · macOS · Linux · Web (lite)"]
    CORE["Rust core (mm_cut_core)<br/>timeline · captions · export plan · AI jobs"]
    MODELS["On-device AI models (stage 2)<br/>Whisper · ONNX matting · Burmese TTS"]
    FFMPEG["Bundled FFmpeg<br/>export execution (stage 2)"]
    UI -->|"flutter_rust_bridge + cargokit"| CORE
    CORE --> MODELS
    CORE --> FFMPEG
```

The Dart side implements the same core logic behind a `CoreService`
interface (`lib/core/`), mirroring the Rust crate, so the editor is fully
usable and both sides are unit-tested. flutter_rust_bridge bindings are
generated and committed (2.11.1); the cargokit FFI plugin in
`rust_builder/` compiles/links the Rust core in native platform builds,
and the app verifies a real `core_version()` round-trip at startup,
falling back to Dart honestly when the library is absent. Details:
[docs/architecture.md](docs/architecture.md) ·
[docs/ai-models.md](docs/ai-models.md) ·
[docs/roadmap.md](docs/roadmap.md) ·
[docs/building.md](docs/building.md)

## Screenshots

Screenshots are added with each release under
[`docs/screenshots/`](docs/screenshots/). If the folder is empty for this
version, run the app — the demo project shows the editor immediately.

## Build & run

Requirements: Flutter (Dart ^3.9.2) and Rust (stable, via rustup — cargokit
needs it to compile the core in native builds). Pinned dependencies:
`flutter_rust_bridge` 2.11.1 and `file_picker` 11.0.3.

```bash
# App (pick your platform)
flutter pub get
flutter devices             # find your device id
flutter run -d windows      # or: -d linux / -d macos / -d chrome / -d <android-device-id>

# Tests
flutter analyze
flutter test
cd rust_core && cargo test
```

Per-platform setup and known constraints: [docs/building.md](docs/building.md).

## Releases

Test builds are published on GitHub Releases, built by CI on the
version tag and attached to the release (with `SHA256SUMS`):

- **Android** — `mm-cut-android-<tag>.apk`
- **Windows** — `mm-cut-windows-<tag>-setup.exe` installer, or the
  portable `mm-cut-windows-<tag>.zip` (`mm_cut.exe` plus its DLLs and
  `data/` folder — keep them together, the exe alone will not run)
- **macOS** — `mm-cut-macos-<tag>.dmg` (drag `mm_cut.app` to
  Applications; unsigned, first launch right-click > Open) or the
  `.zip` of the app
- **Linux** — `mm-cut-linux-<tag>.deb`
  (`sudo apt install ./mm-cut-linux-<tag>.deb`) or the portable
  `.tar.gz` bundle
- **Web** — `mm-cut-web-<tag>.zip` (serve with any static server)

AI sidecars (whisper-cli, ONNX matting) ship as separate
`mm-cut-sidecars-<os>-<tag>.zip` / `mm-cut-onnx-<os>-<tag>.zip`
assets. See the release notes for exactly what is and is not included.

## License

MIT — see [LICENSE](LICENSE). Copyright (c) 2026 Arkar Yan.

AI model licenses differ per model (e.g. Whisper MIT, MediaPipe/MODNet
Apache-2.0 incl. Nara Mini v1 with attribution, Meta MMS-TTS
CC BY-NC non-commercial) — see
[docs/ai-models.md](docs/ai-models.md) before redistributing a build with
models bundled.


## Windows MSIX (experimental)

The `.msix` asset is self-signed in CI, not Microsoft Store
signed. To install: first trust the bundled
`mm-cut-windows-<tag>-msix.cer` (right-click → Install
Certificate → Local Machine → Trusted People), then open the
`.msix`. The setup.exe / portable zip need no certificate.
