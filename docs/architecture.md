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

## v0.1.0 reality (honest status)

- The Rust core is real and unit-tested (`cargo test`), pure std, zero crates.
- The Dart side implements the **same logic** behind `CoreService`
  (`lib/core/core_service.dart`) and is unit/widget-tested. This keeps the
  editor fully usable today.
- **flutter_rust_bridge is not connected yet.** `rust_core/src/api.rs` is the
  surface it will expose; `ModelManager` and `ExportExecutor` interfaces are
  defined with honest "not available yet" implementations.
- AI panels show model status only. No AI result is ever faked.

## Stage 2 wiring plan (flutter_rust_bridge)

1. Add `flutter_rust_bridge` codegen; generate Dart bindings from `api.rs`.
2. Build `mm_cut_core` per platform (Android NDK, Windows MSVC, macOS/iOS
   Xcode, Linux) in CI; link via the bridge's native-assets support.
3. Swap `LocalCoreService` for the bridge-backed service behind the same
   interface; keep Dart tests as the contract, Rust tests as the engine proof.
4. Add native engines behind the Rust core: sherpa-onnx (captions + voice),
   ONNX Runtime / MediaPipe (matting), bundled FFmpeg (export).

## Data model

- `Clip`: source path (or `demo://`), source duration, trim window.
- `CaptionCue`: start/end seconds + text; SRT is generated, never stored
  as the source of truth.
- `ExportSettings`: resolution/fps/bitrate; watermark is always `false`.
- `AiJobDescriptor` / `ModelSpec`: engine, model requirement, size, license,
  commercial-use flag, installed state.

Project files (stage 2) will be plain JSON so projects stay portable and
diffable.
