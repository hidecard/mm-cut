# Architecture

Mm Cut = **Flutter UI + Rust core**, cross-platform, on-device AI, no API.

```mermaid
flowchart TB
    subgraph UI["Flutter UI (Dart)"]
        EDITOR["Editor screen<br/>preview · timeline · captions · AI panels · export"]
        SVC["CoreService / ModelManager / ExportExecutor<br/>(interfaces in lib/core/)"]
        EDITOR --> SVC
    end
    subgraph CORE["Rust core — mm_cut_core (rust_core/)"]
        TL["timeline.rs<br/>clips · trim · split · reorder"]
        CAP["caption.rs<br/>cues · SRT"]
        EXP["export.rs<br/>FFmpeg plan as data"]
        AI["ai.rs + models.rs<br/>AI jobs · model catalog"]
        API["api.rs<br/>bridge surface"]
    end
    subgraph NATIVE["Stage 2 native engines (on-device)"]
        WHISPER["Whisper / sherpa-onnx<br/>auto captions"]
        MATTE["MediaPipe / ONNX matting<br/>background removal"]
        TTS["sherpa-onnx Burmese TTS<br/>AI voice"]
        FFMPEG["Bundled FFmpeg<br/>export execution"]
    end
    SVC -->|"flutter_rust_bridge (stage 2)"| API
    API --> TL & CAP & EXP & AI
    AI --> WHISPER & MATTE & TTS
    EXP --> FFMPEG
```

## Why Flutter + Rust

- **Flutter**: one UI codebase for Android, iOS, Windows, macOS, Linux
  (web as a lite/preview target). Timeline/preview performance on phones is
  far better than a WebView shell.
- **Rust core**: the heavy, correctness-critical engine — timeline math,
  caption timing, export planning, model management, and (stage 2) native
  inference bindings — in one fast, memory-safe, testable crate shared by
  every platform.
- **Go + React (Wails)** was considered: great for desktop, but mobile
  support is experimental, and CapCut-style editing is phone-first.
- **React + Rust (Tauri)** was considered: good desktop story, but the
  phone UI would run in a WebView.

## Current reality (honest status, 0.1.3 in preparation)

- The Rust core is real and unit-tested (`cargo test`); its only crate
  dependency is flutter_rust_bridge itself.
- The Dart side implements the **same logic** behind `CoreService`
  (`lib/core/core_service.dart`) and is unit/widget-tested. It serves
  sync hot paths (playhead/trim) and is the fallback when the native
  library is absent.
- **flutter_rust_bridge bindings are generated and committed**, and the
  cargokit plugin in `rust_builder/` compiles/links the core in native
  platform builds (Android/iOS/Linux/macOS/Windows). Async calls
  (split/SRT/export-plan/version) route through `BridgeCoreService`.
  Native linking is CI-verified on release tags — the dev VM has no
  Android SDK/CMake, so it is not locally verified. Web has no wasm
  build yet and uses the Dart fallback.
- The model manager core (download/verify/cache state machine) is real on
  both sides; no model source is pinned yet, so installs stay disabled.
- FFmpeg export execution is real on native platforms: the plan runs as
  a process with `-progress` streaming, cancellation, output-file
  verification and honest missing-binary guidance
  (`lib/core/ffmpeg_export_executor_io.dart`, pure parsers in
  `lib/core/ffmpeg_tools.dart`). No FFmpeg binary is bundled yet
  (LGPL/GPL choice in docs/building.md); the locator already checks the
  bundled sidecar path. ffprobe extends duration probing to
  MKV/WebM/MP3 when installed. Web export is honestly unavailable.
- AI panels show model status only. No AI result is ever faked.

## FRB wiring status (verified 2026-12-15)

Done and verified in the build VM:

- pub.dev and crates.io are reachable; `flutter_rust_bridge` **2.11.1**
  pinned on both sides (Dart package + Rust crate).
- `flutter_rust_bridge_codegen 2.11.1` + `cargo-expand` install and run;
  bindings generated from `rust_core/src/api.rs` into `lib/src/rust/` and
  `rust_core/src/frb_generated.rs` (config: `flutter_rust_bridge.yaml`).
  Regenerate with: `flutter_rust_bridge_codegen generate`
  (note: codegen injects `mod frb_generated;` at the top of `lib.rs` —
  move it below the `//!` doc comments or Rust fails with E0753).
- `lib/core/rust_bridge.dart` attempts `RustLib.init()` plus a real
  `core_version()` round-trip at startup and falls back honestly to the
  Dart core when the native library is absent (always on web, until the
  wasm build lands). The Export panel shows which core is active.
- Cargokit native linking landed via `flutter_rust_bridge_codegen
  integrate --rust-crate-dir rust_core` (demo overlay discarded; only
  the `rust_builder/` glue kept). CI platform jobs install the Rust
  toolchain; a macOS job was added. First tag run after this change is
  the native-linking verification — watch it before claiming success.
- `BridgeCoreService` (`lib/core/bridge_core_service.dart`) routes
  async core calls through the generated bindings when ready; any
  bridge failure drops the adapter and falls back to Dart. Fake-adapter
  tests prove routing + fallback.
- Real media import: file_picker + MP4/MOV `mvhd` / WAV metadata probe
  (`lib/core/media_import.dart`, `media_probe_io.dart`). Unknown
  containers block import; durations are never fabricated.

Remaining, in order:

1. Verify cargokit native builds + a real bridge call on the next CI
   tag run (Android/Windows/Linux/macOS artifacts); fix forward if red.
2. Timeline thumbnails + waveform UI (extraction layer done); bundled
   FFmpeg binary after the LGPL/GPL licensing choice; silent-clip
   silence insertion in the export plan (probe-driven).
3. Web: `flutter_rust_bridge_codegen build-web` wasm artifacts +
   cross-origin-isolation headers for the web lite build.
4. Add native engines behind the Rust core: sherpa-onnx (captions +
   voice), ONNX Runtime / MediaPipe (matting).

## Data model

- `Clip`: source path (or `demo://`), source duration, trim window.
- `CaptionCue`: start/end seconds + text; SRT is generated, never stored
  as the source of truth.
- `ExportSettings`: resolution/fps/bitrate; watermark is always `false`.
- `AiJobDescriptor` / `ModelSpec`: engine, model requirement, size, license,
  commercial-use flag, installed state.

Project files (stage 2) will be plain JSON so projects stay portable and
diffable.
