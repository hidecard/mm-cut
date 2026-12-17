# Building Mm Cut

## Requirements

- Flutter stable with Dart ^3.9.2 (developed on Flutter 3.35.7 / Dart 3.9.2)
- Rust stable via **rustup** (cargokit compiles `rust_core/` during native
  platform builds and adds Android targets through rustup)
- Platform toolchains as needed: Android SDK/NDK, Visual Studio (Windows),
  Xcode (macOS/iOS), clang/cmake/ninja + GTK (Linux)

Pinned dependencies: `flutter_rust_bridge` 2.11.1 and `file_picker`
11.0.3 (pub.dev), `flutter_rust_bridge =2.11.1` (crates.io), plus the
local cargokit plugin in `rust_builder/`. First `flutter pub get` /
`cargo test` need registry access; afterwards the caches work offline.

## Commands

```bash
flutter pub get

# Run (choose a device)
flutter devices
flutter run -d windows    # Windows desktop
flutter run -d <device-id> # Android phone/emulator (id from `flutter devices`)
flutter run -d linux      # Linux desktop
flutter run -d macos      # macOS desktop
flutter run -d chrome     # Web (lite/preview target)

# Verify
flutter analyze
flutter test
cd rust_core && cargo test && cd ..

# Release builds
flutter build web --release
flutter build apk --release        # needs Android SDK
flutter build windows --release    # needs Windows + Visual Studio
flutter build linux --release      # needs Linux desktop toolchain
flutter build macos --release      # needs macOS + Xcode
flutter build ios --release        # needs macOS + Xcode (+ signing to ship)
```

CI (`.github/workflows/build.yml`) runs analyze + tests on every push and
builds Android/Windows/Linux/macOS/web artifacts on version tags (`v*`),
installing the Rust toolchain in each native job so cargokit can compile
the core; those artifacts are attached to the GitHub Release, so releases
get real platform binaries even when a local machine cannot build them
all. Native cargokit linking is verified by these CI builds.

Release assets per tag (all covered by `SHA256SUMS`):

| Platform | Assets |
| --- | --- |
| Android | `mm-cut-android-<tag>.apk` (arm64-v8a; bundles whisper/ONNX sidecars + LGPL FFmpeg 7.1.1 as jniLibs `libffmpeg.so`/`libffprobe.so`, native mpeg4/aac, no drawtext/subtitles), `mm-cut-android-<tag>.aab` (Play Store bundle; debug-signed until keystore secret set) |
| Windows | `mm-cut-windows-<tag>-setup.exe` (Inno Setup installer), `mm-cut-windows-<tag>.zip` (portable: `mm_cut.exe` + DLLs + `data/` — the exe alone will not run) |
| macOS | `mm-cut-macos-<tag>.dmg` (app + Applications symlink, unsigned), `mm-cut-macos-<tag>.zip` |
| Linux | `mm-cut-linux-<tag>.deb` (bundle in `/usr/lib/mm-cut`, `mm-cut` wrapper in `/usr/bin`, desktop entry; Depends: libgtk-3-0, libglib2.0-0, liblzma5), `mm-cut-linux-<tag>.tar.gz`, `mm-cut-linux-<tag>-x86_64.AppImage` (appimagetool 1.9.1 pinned + SHA-256 verified; host GTK 3 still required) |
| Web | `mm-cut-web-<tag>.zip` |
| Sidecars | `mm-cut-sidecars-<os>-<tag>.zip`, `mm-cut-onnx-<os>-<tag>.zip` |

## Known constraints

- **One machine cannot build everything.** iOS/macOS need a Mac; Windows
  binaries need Windows. Use CI artifacts for the other platforms.
- **Android APK** needs the Android SDK; without it, test the web build or
  a desktop build instead — never claim an APK exists unless it built.
- **AI models are not in the repo.** They download once at runtime
  (stage 2+); see [ai-models.md](ai-models.md).
- **FFmpeg export execution** runs the core-generated plan as a real
  process on native platforms with progress + cancellation
  (`lib/core/ffmpeg_export_executor_io.dart`). Windows/Linux packages bundle an LGPL FFmpeg (below);
  macOS/Android do not yet. The
  locator searches, in order: user-configured path, `MM_CUT_FFMPEG` /
  `MM_CUT_FFPROBE` environment variables, `MM_CUT_SIDECAR_DIR`, a
  bundled sidecar next to the executable (`sidecars/ffmpeg`, legacy
  `ffmpeg/ffmpeg`, `ffmpeg`), then `PATH`. The same unified locator
  finds `whisper-cli`, `mm-cut-matting` and `mm-cut-tts` — see
  [sidecars.md](sidecars.md) for the full table, env vars and CI
  packaging. Without FFmpeg
  the Export panel says so plainly and nothing is exported. Web cannot
  run local processes, so web export is honestly unavailable.
- **FFmpeg licensing / bundling decision (v0.1.21):** FFmpeg is
  LGPL-2.1+; builds with GPL components (libx264/libx265) make the
  combined binary GPL. Decision: bundle the **BtbN LGPL static**
  build (pinned `ffmpeg-n8.1.3-1018-g945159fc5b-{win64,linux64}-lgpl-8.1`,
  BtbN/FFmpeg-Builds release `autobuild-2026-11-30-12-45`) into
  Windows/Linux packages
  under `sidecars/` with its `LICENSE.txt` as
  `ffmpeg-LICENSE.txt`. LGPL obligations: ship the license, do not
  restrict replacing the binary (it is a separate file the user can
  swap — the locator also honours `MM_CUT_FFMPEG` first), and offer
  corresponding source: FFmpeg source at ffmpeg.org plus BtbN build
  scripts at github.com/BtbN/FFmpeg-Builds. The LGPL build has **no
  libx264**: export probes `ffmpeg -encoders` and switches to
  libopenh264 when present, else native `mpeg4` (same bitrate,
  lower quality/bit — the documented trade-off). A user-installed
  GPL FFmpeg with libx264 is still preferred automatically via
  PATH/env order. **macOS:** no BtbN build; evermeet.cx builds are
  GPL — not bundled, user-installed FFmpeg only until an LGPL macOS
  build is chosen/built. **Android:** no LGPL static FFmpeg chosen
  (FFmpegKit discontinued 2025-01-06); export on Android waits on
  that choice — whisper/ONNX sidecars bundle via jniLibs (below).
  Pinned since v0.2.2 (no floating `latest`): the month-end
  autobuild tag is kept upstream for two years (daily builds only
  14 days), and CI verifies each archive against that release's
  `checksums.sha256` before packaging. Bump tag + version together
  in `.github/workflows/build.yml` (`FFMPEG_BTBN_*`).
- **Android sidecars:** whisper-cli + ONNX runners cross-build in CI
  (NDK / aarch64-linux-android) as jniLibs `lib*.so`
  (`libwhisper_cli.so`, `libmm_cut_matting.so`, `libmm_cut_tts.so`),
  extracted via `extractNativeLibs=true` to `nativeLibraryDir` and
  exec'd from there — the Android 10+ W^X-compliant location.
  arm64-v8a only; real-device verification still owed.
- **Media import** probes MP4/MOV/WAV durations from container metadata,
  and MKV/WebM/MP3/etc. via ffprobe when it is installed. Unknown
  durations block the import — they are never guessed.
- Web is a lite/preview target: the Rust core has no wasm build yet (Dart
  fallback), and heavy on-device AI / large-file export are native-app
  features.
