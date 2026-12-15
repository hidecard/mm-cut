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

## Known constraints

- **One machine cannot build everything.** iOS/macOS need a Mac; Windows
  binaries need Windows. Use CI artifacts for the other platforms.
- **Android APK** needs the Android SDK; without it, test the web build or
  a desktop build instead — never claim an APK exists unless it built.
- **AI models are not in the repo.** They download once at runtime
  (stage 2+); see [ai-models.md](ai-models.md).
- **FFmpeg export execution** is the next stage (bundled FFmpeg); today
  the core generates and shows the export plan.
- **Media import** probes MP4/MOV/WAV durations from container metadata;
  MKV/WebM/MP3 probing arrives with FFmpeg. Unknown durations block the
  import — they are never guessed.
- Web is a lite/preview target: the Rust core has no wasm build yet (Dart
  fallback), and heavy on-device AI / large-file export are native-app
  features.
