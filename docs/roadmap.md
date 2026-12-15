# Roadmap

Principle at every stage: **free, no API, on-device, no watermark.**
Each stage ships only when verified (tests + real-device check where
possible); AI panels never fake a result.

## Stage 1 — Editor shell + Rust core (v0.1.0)

- [x] Flutter editor UI: preview, aspect presets, timeline
      (trim/split/delete/reorder), caption cue editor + SRT preview
- [x] AI tool panels with honest model status; export panel + plan
- [x] Rust core: timeline, captions/SRT, export plan, AI jobs, model catalog
- [x] Dart core interfaces mirroring Rust; unit + widget tests both sides
- [x] Docs, README (EN + Burmese), MIT license, CI, release prep

## Stage 2 — Native wiring + real media

- [x] flutter_rust_bridge + cargokit: UI calls the Rust core natively on
      Android/iOS/Linux/macOS/Windows (split/SRT/export-plan/version via
      BridgeCoreService, Dart fallback on web/tests/missing library;
      native builds CI-verified on release tags)
- [ ] Web wasm build of the Rust core (web uses Dart fallback today)
- [x] Import real video (file_picker) with real MP4/MOV/WAV duration
      probing; unknown containers blocked, never guessed
- [x] MKV/WebM/MP3 probing via ffprobe when installed (container parser
      first for MP4/MOV/WAV); thumbnail/waveform extraction builders +
      executor ready, timeline UI wiring remains
- [x] Timeline thumbnails + waveform UI (real FFmpeg frame/waveform
      when located, honest placeholder otherwise)
- [ ] Photo/audio import
- [x] FFmpeg export execution with real progress + cancellation (native;
      uses installed FFmpeg — bundled binary waits on the LGPL/GPL
      licensing choice in docs/building.md; web honestly unavailable)
- [ ] Project save/load (JSON), undo/redo
- [x] Model manager core: download-once state machine, SHA-256 verify
      (pure Dart + pure Rust, known-answer tested), cache layout, delete,
      progress + failure reporting; AI panels show real manager state
- [x] Pin Whisper base download URL + SHA-256 + size (verified firsthand
      2026-12-15; other models stay disabled until pinned — never fake a
      source)

## Stage 3 — Auto captions (on-device)

- [x] Pipeline groundwork: 16 kHz WAV extraction plan, whisper runner
      abstraction, JSON → cue parsing, language picker, gated Generate
      button; whisper.cpp smoke transcription verified in dev VM
- [x] Unified sidecar locator + runner auto-wiring (env override /
      `MM_CUT_SIDECAR_DIR` / bundled `sidecars/` / PATH); CI builds
      pinned whisper.cpp v1.9.6 sidecar for Windows/Linux/macOS on
      release tags (first tag run to prove; Android jniLibs route
      deferred — docs/sidecars.md)
- [ ] Bundle whisper sidecar into desktop app packages + verify
      in-app transcription on a real device
- [ ] Whisper / sherpa-onnx inference in the Rust core
- [ ] Burmese + English, word-level timing, editable cues, caption styles
- [ ] Model choice: base (fast) vs small (better Burmese); honest accuracy
      notes in-app

## Stage 4 — AI background removal (on-device)

- [x] Pipeline groundwork: u2netp ONNX model pinned + installable
      (verified download/SHA-256/licenses), frame-extraction plan,
      matting runner abstraction, alpha-composite plan
      (transparent/blur/color), style picker, gated Remove button;
      matting smoke test not run (no onnxruntime in dev VM)
- [x] ONNX runner crate skeleton (`tools/mm-cut-onnx-runner`,
      mm-cut-matting/mm-cut-tts, pure processing math tested,
      inference behind opt-in `ort` feature; decision vs sherpa-onnx
      in docs/sidecars.md)
- [x] Real u2netp inference wired in mm-cut-matting (`ort` feature:
      PNG frames -> 320x320 reference preprocessing -> fused mask ->
      grayscale matte PNGs) + CI `build-onnx-runner` job attaching
      `mm-cut-onnx-<os>-<tag>.zip` on release tags
- [ ] Smoke-verify matting end-to-end (mask stats + FFmpeg composite)
      and first CI ort build; then in-app removal on a real device
- [ ] MediaPipe selfie segmentation for live preview
- [ ] ONNX matting (e.g. MODNet) for quality export
- [ ] Replace with color / image / blur; edge feathering

## Stage 5 — AI voice (on-device, Burmese first)

- [x] Offline Burmese TTS model pinned: Nara Mini v1 Shoon voice
      (Apache-2.0, verified download + SHA-256; MMS-TTS stays CC BY-NC
      personal-testing only). Other 3 Nara voices pin after own
      verification. No official Burmese Piper voice exists.
- [x] Text normalization (Burmese punctuation/digits), TTS runner
      abstraction, voice-WAV → timeline clip plan, gated UI panel;
      synthesis smoke test not run (no ONNX TTS runner in dev VM)
- [ ] Verify `ort` TTS inference + bundle ONNX TTS sidecar + in-app
      synthesis; speed/pitch controls; English voices

## Stage 6 — Editor depth

- [ ] Silence auto-cut, noise reduction (on-device)
- [ ] Transitions, filters, text templates, stickers, keyframes (basic)
- [ ] Multi-track audio, music library (royalty-free, bundled/offline)

## Stage 7 — Platform releases

- [ ] Android (APK/AAB), Windows installer, Linux AppImage/tarball
- [ ] macOS + iOS (signing/notarization), web lite
- [ ] GitHub Releases with SHA256SUMS for every artifact
