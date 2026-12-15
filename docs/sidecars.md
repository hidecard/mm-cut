# Sidecar packaging

Mm Cut runs its heavy engines as **local sidecar processes** — no API
key, no server, no per-use fee. The app locates every tool the same
way (`lib/core/sidecar.dart`, mirrored in `rust_core/src/sidecar.rs`):

1. user-configured path
2. per-tool environment override
3. `MM_CUT_SIDECAR_DIR` (one folder holding every sidecar)
4. bundled `sidecars/` folder next to the app executable
   (legacy `ffmpeg/` subfolder still checked for FFmpeg/ffprobe),
   then the executable folder itself
5. `PATH`

When a binary is found, the matching panel's Generate button enables
automatically (model must also be installed). When it is not, the
panel names the exact environment variable to set. Nothing is faked.

| Tool | Binary | Env override | Status |
|---|---|---|---|
| FFmpeg | `ffmpeg` | `MM_CUT_FFMPEG` | BtbN LGPL static bundled on Windows/Linux (no libx264; encoder adapts); user-installed on macOS/Android (building.md) |
| ffprobe | `ffprobe` | `MM_CUT_FFPROBE` | same as FFmpeg |
| Whisper (auto captions) | `whisper-cli` | `MM_CUT_WHISPER_CLI` | CI builds pinned whisper.cpp **v1.9.6** (MIT) for Windows/Linux/macOS on release tags and **bundles it into the desktop packages** (`sidecars/` in zip/setup.exe/tar.gz/.deb, `Contents/MacOS/sidecars/` in the macOS app); also attached separately as `mm-cut-sidecars-<os>-<tag>.zip` |
| Matting (background removal) | `mm-cut-matting` | `MM_CUT_MATTING_RUNNER` | real u2netp inference wired in `tools/mm-cut-onnx-runner/` behind the `ort` feature (PNG frames in, grayscale matte PNGs out); CI `build-onnx-runner` builds it on release tags and bundles it into the desktop packages the same way — first bundled tag run + local smoke still have to prove it |
| TTS (Burmese voice) | `mm-cut-tts` | `MM_CUT_TTS_RUNNER` | same crate; CI now builds and bundles it alongside `mm-cut-matting` |

## ONNX runner decision: tiny Rust runner (`ort`) over sherpa-onnx prebuilt

Evaluated 2026-12-15:

- **sherpa-onnx prebuilt** is a capable offline ASR/TTS stack, but
  Mm Cut's two ONNX jobs are not its shapes: u2netp matting is a
  plain image→mask model (not ASR/TTS), and the pinned Nara Mini
  voice is a custom Kokoro-based package (`encoder.onnx` +
  `decoder.onnx` + `voice.json`), not a sherpa-onnx TTS model layout.
  Shipping sherpa-onnx would still leave both jobs needing custom
  glue, plus a large extra runtime.
- **Tiny Rust runner with `ort`** (ONNX Runtime, MIT; `ort` crate
  MIT/Apache-2.0) serves both jobs from one small crate we control,
  reuses the project's Rust toolchain, and keeps argument shapes
  identical to what the Dart core already builds. Caveat, verified
  firsthand: `ort` is still pre-release (pinned exactly
  `=2.0.0-rc.15`), so it stays behind an opt-in cargo feature until
  inference is verified end-to-end; the default build is pure-std
  (arg parsing, u2netp resize/normalize/mask math, WAV writing —
  unit-tested) and the binaries **refuse honestly** without the
  feature instead of faking output.

## Android

No sidecar job for Android yet, and the APK does not bundle
sidecars: apps cannot freely exec bundled binaries from arbitrary
paths (SELinux blocks exec from app data dirs). The feasible route
is jniLibs — cross-compile whisper.cpp + the ONNX runner with the
NDK for arm64-v8a/armeabi-v7a/x86_64, ship them renamed as
`libwhisper-cli.so` / `libmm-cut-matting.so` / `libmm-cut-tts.so`
under `android/app/src/main/jniLibs/<abi>/` with
`extractNativeLibs=true`, and teach the locator to look in
`nativeLibraryDir`. That needs NDK CI jobs, locator changes and
on-device exec verification, so it is deliberately not faked in the
workflow yet; Android panels keep showing the honest reason.

## What CI still has to prove

- First tag run of `build-sidecars`: whisper.cpp v1.9.6 static build
  on Windows/Linux/macOS and the release-asset attach step.
- A bundled `sidecars/whisper-cli` next to a real desktop build
  enabling Auto Caption Generate with the pinned model (the locator
  + runner path is already smoke-tested locally with a real
  whisper-cli and the pinned ggml-base model).
- First `build-onnx-runner` CI run (ort binary download + link on
  Windows/Linux/macOS) and a real matting smoke (mask stats +
  FFmpeg composite) — inference code is wired but not yet
  smoke-verified in the dev VM.
- `ort` TTS inference for the Nara voice, then bundling that
  binary the same way.

## Android (arm64-v8a)

Sidecars ship as jniLibs `lib*.so` (`libwhisper_cli.so`,
`libmm_cut_matting.so`, `libmm_cut_tts.so`; FFmpeg names reserved:
`libffmpeg.so`/`libffprobe.so`). `extractNativeLibs=true` extracts
them to `nativeLibraryDir`; `MainActivity` exposes it over the
`mm_cut/native` channel and the locator checks it after env
overrides. CI job `build-android-sidecars` cross-builds them
(best-effort: APK ships without them on failure). First tag run +
real-device exec verification still owed — do not claim Android AI
works until both pass.
