# Changelog

All notable changes to Mm Cut are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/); versions
follow [Semantic Versioning](https://semver.org/).

## [0.8.0] — 2026-12-27

### Changed
- **UI/UX responsive refresh (CapCut-like)** — home is now hero
  New-project CTA → templates rail (aspect-visual cards) →
  projects (duration badge) → AI pack / update settings, instead
  of the AI pack burying templates and projects. Editor top bar
  shows the project name with undo **and redo** always visible
  and a labelled Export button from 360px up.
- **Editor declutter** — selected-clip controls come first
  (templates collapse into one tile), phone timeline keeps only
  Add / Split / Delete inline with zoom + reorder in a labelled
  overflow menu, export panel opens with a summary card + big
  Export CTA (FFmpeg plan collapses to Advanced), AI sub-tabs
  gain icons, aspect chips and caption-cue buttons meet the
  48px touch target.
- **Responsive system** — shared breakpoints
  (320 compact / 600 medium / 900 expanded / 1200 large),
  side-panel width scales 300/360/400, phone preview share
  tuned so the bottom-sheet panel shows more, help sheet and
  diagnostics cap their width on desktop. Verified no-overflow
  at 320/360/390/landscape/tablet/desktop, light + dark,
  text scale 1.0 and 1.3 (`test/ui_system_test.dart`), with
  regenerated golden screenshots incl. new 320px captures.
- Diagnostics report now stamps the real app version (was a
  stale hard-coded default).

### Notes
- No new features and no fake UI: every control still does
  exactly what it did in v0.7.0. Phone test + Android keystore
  still owed; MSIX remains self-signed/experimental.

## [0.7.0] — 2026-12-27

### Added
- **Export quality** — resolution tiers up to the 2160 (4K-height)
  tier, labelled by actual frame size for the chosen aspect
  (3840×2160 at 16:9, 1214×2160 at 9:16); 24/30/60 fps choices;
  video bitrate auto-scales with pixels × fps (~4.5 Mbps
  1280×720@30, ~10 Mbps 1920×1080@30, 3840×2160@60 clamped to
  60 Mbps) and is shown in the export panel. FPS persists in the
  project file.
- **SRT import (paste)** — captions panel import dialog with
  append/replace; the pure-Dart parser handles BOM, CRLF,
  optional cue numbers, comma/dot milliseconds, multi-line text
  and stripped tags, skips invalid blocks, sorts cues and fixes
  end ≤ start. Invalid paste shows an error and imports nothing.
- **Audio EQ + loudness normalize** — Bass boost / Voice / Bright
  final-mix EQ presets (FFmpeg `equalizer` bands) and a
  single-pass `loudnorm=I=-14:TP=-1.5:LRA=11` toggle, applied to
  the finished mix in export (single-clip exports included).
  Persisted in the project file.
- **Picture-in-picture overlay** — image (looped) or video
  overlay picked or pathed in the export panel, corner position,
  size 15–50% of frame width, start/length window (0 = to end),
  composited with FFmpeg `overlay` + enable window. Overlay
  audio is not mixed; preview does not show PIP. Persisted.
- **Chroma/mask background compositing** — a clip with chroma key
  or a mask shape can composite over a background image/video
  (scaled/cropped to frame, video loops, audio unused) instead
  of black; foreground alpha is kept through the composite and
  colour/fade/text apply after it. Without a background, v0.6
  black behaviour is unchanged. Preview is badge-only.
- Export plans using chroma/mask/background/PIP/EQ/loudnorm now
  route to the Dart core even on native builds (the Rust bridge
  schema does not model them yet) instead of silently dropping
  those steps.

### Notes
- Phone test + Android keystore still owed; MSIX remains
  self-signed/experimental. Voice clone still not faked.

## [0.6.0] — 2026-12-25

### Added
- **Chroma key (green/blue screen)** — real FFmpeg `chromakey` +
  `despill` in export, composited over black, strength slider.
  Preview is badge-only (cannot key decoded surface honestly).
- **Mask shapes** — circle / rounded / rectangle; export via
  FFmpeg `geq` alpha (outside black), preview clips to shape.
- **Keyframe easing curves** — linear / ease-in / ease-out /
  ease-in-out / smooth per point; same polynomial in preview
  interpolation and FFmpeg export expression.
- **Caption cleanup** — Burmese punctuation spacing (၊ ။),
  duplicated terminal punctuation removed, long cues broken
  into two lines at ၊/space. Applied to Whisper + freecoco cues.
- Voice clone is NOT included — no honest on-device model yet;
  not faked.

### Fixed
- **MSIX packaging** — v0.5.0 step exited 1: manifest logos
  pointed at `app_icon.ico` (MakeAppx requires PNG). Now PNG
  logos, non-tag guard, SDK search fallbacks, per-step CI log
  echoes with exit codes. Still self-signed/experimental,
  continue-on-error.

## [0.5.0] — 2026-12-25

### Added
- **Effects library expanded** — 12 colour filters grouped
  Basic/Warm/Cool/Drama (new Sunset, Golden hour, Vintage film,
  Forest, Pastel, Noir, Dramatic; real FFmpeg eq/colorbalance/
  vignette export, colour-matrix preview — vignette is export-only),
  9 transitions (new Wipe, Smooth slide, Circle open, Radial,
  Fade to black; export xfade exact, preview approximates
  circle/radial/fade-black as opacity ramp), 6 animations (new
  Pan left/right, Pulse zoom via zoompan), 8 caption styles
  (new Neon pink, Boxed, Minimal), 13 text templates and
  16 stickers. Effect picker is grouped + searchable; home
  template rail is searchable (English + Burmese).
- **12 project templates** — new Food Review, Travel Diary,
  Birthday, Product Sale, Noir Story, Vintage Memory.
- **One-tap update download** — update banner Download button
  opens the platform asset in the system browser via
  url_launcher 6.3.2 (Android then offers install; no silent
  install, no REQUEST_INSTALL_PACKAGES). If the browser cannot
  open, the link is copied instead; Copy link stays.
- **Windows MSIX (experimental, self-signed)** — CI packs the
  Release bundle with MakeAppx and signs with a CI-generated
  self-signed cert; the .cer ships beside it and must be trusted
  before install. Not Microsoft Store signed.

## [0.4.1] — 2026-12-25

### Fixed
- **cargo fmt** — formatted `tools/mm-cut-onnx-runner/src/asr.rs`,
  `asr_engine.rs` and `lib.rs`. CI #384 failed the fmt check, so the
  v0.4.0 release published no binaries; v0.4.1 carries the same
  v0.4.0 changes (UI/UX audit, freecoco karaoke word timing, iOS
  unsigned CI) with formatting fixed. No behaviour change.

## [0.4.0] — 2026-12-25

### Changed
- **UI/UX audit pass (all screens)** — Burmese text no longer clips:
  title/label/chip/nav line-heights raised (1.35–1.45), chips taller
  with larger labels, bottom-nav labels 12px, slider thumb/overlay
  bigger, list tiles 56px, timeline tool buttons full 48×48 touch
  targets, time-ruler labels 11px. Checked home/editor panels/
  diagnostics/help/export/AI at phone 360/390, landscape, tablet,
  desktop, light/dark, textScale 1.3 (ui_system matrix + screenshots).
- **freecoco caption word timing** — mm-cut-asr now emits phrase
  timing from real CTC frame spans (frame duration = chunk/frames,
  split at ၊/။), parsed into cue words so Burmese karaoke burn-in
  works with the default engine, not only Whisper. Timing is model
  frame timing, not human-verified; phone check still owed.
- **iOS unsigned CI build** — tag CI builds `flutter build ios
  --no-codesign` and attaches `mm-cut-ios-<tag>-unsigned.zip`.
  NOT installable on a stock iPhone / App Store ready: Apple
  Developer certificate + signing remain owner-blocked, as do
  Android keystore, Windows Authenticode, macOS notarization,
  MODNet/MediaPipe models (unpinned, never fake a source) and the
  web Rust wasm build (Dart fallback stays, stated in-app/docs).

## [0.3.2] — 2026-12-17

### Added
- **App auto-update check** — on launch (native builds) Mm Cut
  asks the GitHub releases API for the latest tag; only a
  strictly newer, non-prerelease tag shows a home banner with
  the platform download asset (APK / setup.exe / DMG / AppImage,
  release page as fallback) and a copy-link action. Offline,
  rate-limited or malformed responses fail silently — no fake
  update, launch never blocks. A "Check for updates" switch on
  home disables it (persisted; disabled = no request at all).
  Web does not check (served fresh).
- **Model update check** — the AI pack card can re-hash every
  installed pinned model against the catalog SHA-256 and
  re-download any stale/corrupt copy ("Check model updates").
  Explicit tap only; matching models report up to date.

## [0.3.1] — 2026-12-17

### Added
- **Blended transition preview** — while the playhead is inside
  a transition overlap, preview now renders both clips and
  blends them with the same clamped overlap window the export
  FFmpeg `xfade` uses: fade ramps the incoming clip's opacity
  0→1, dissolve uses the same opacity ramp as an approximation
  (export dissolve is per-pixel random), and slide translates
  the incoming clip in from the right while the outgoing clip
  moves left. The incoming clip keeps the decoded video surface
  and caption; the outgoing clip renders from its thumbnail/
  photo bytes, so a moving outgoing video is approximated by its
  frame thumbnail during the blend. Export remains exact;
  real-device blend feel still needs Smith's phone check.

## [0.3.0] — 2026-12-17

### Added
- **Multi-track preview audio** — music and voice tracks are now
  audible during preview, synced to the playhead: each track
  starts at its start offset, loops when loop is on, and plays at
  its volume slider (capped at 100% in preview), reusing the
  preview decoder (video_player / media_kit) as an audio-only
  player per track, up to 8 tracks. Auto-ducking is approximated
  in preview: music drops to 25% while a voice track is active or
  a caption cue is on screen (export's sidechain compressor /
  volume envelope remains the exact reference). A track whose
  decoder fails is skipped in preview only, with the count shown
  in the Audio panel; export mixing is unaffected. Real-device
  audibility/sync still needs Smith's phone check — CI and fake-
  player tests prove the wiring, not the sound.

## [0.2.9] — 2026-12-17

### Fixed
- **Linux CI build** — the media_kit_video Linux plugin
  pkg-config-links the *system* libmpv + epoxy (media_kit_libs_linux
  bundles no libmpv), but the build-linux job never installed them,
  so CMake failed on `PkgConfig::mpv` and **v0.2.8 shipped with no
  Linux tar.gz/.deb/AppImage** (APK/AAB/Windows/macOS/web were fine;
  Linux decoded preview was not CI-proven). The job now installs
  `libmpv-dev libepoxy-dev`, the .deb declares
  `libmpv2 | libmpv1, libepoxy0` runtime deps, and the AppImage
  likewise needs host GTK 3 + libmpv. No app behaviour change.

## [0.2.8] — 2026-12-17

### Added
- **Windows/Linux decoded preview playback** via media_kit
  (libmpv, pinned media_kit 1.2.6 / media_kit_video 2.0.1 +
  platform-scoped Windows/Linux libs packages), replacing the
  thumbnail-only fallback on desktop. Android/iOS/macOS keep the
  platform `video_player` decoder unchanged and the Android APK
  gains no libmpv. Play/pause/seek/speed/volume sync to the
  timeline playhead exactly like mobile; any libmpv load failure
  falls back to the FFmpeg thumbnail preview with the reason
  shown. Web still falls back (cannot open local paths).
  Real Windows/Linux device playback is CI + device proof.

## [0.2.7] — 2026-12-17

- CI test fix only: model catalog test now pins Piper LJ Speech +
  config + CMUdict (exact size/SHA-256) instead of counting them as
  unpinned, and the grouped-toolbar test expects the renamed
  "AI voice (Burmese + English)" panel header. The v0.2.6 release
  attached no APK/assets because those two tests failed in CI;
  v0.2.7 carries the full English-voice feature.

## [0.2.6] — 2026-12-17

### Added
- **English AI voice** — Piper `en_US-ljspeech-medium` (LJ Speech
  dataset, public domain, trained from scratch; 63.5 MB pinned with
  SHA-256) as a fifth voice chip beside the four Nara Burmese
  voices. Phonemization uses the CMU Pronouncing Dictionary
  (BSD-2-Clause, 3.6 MB pinned) in our own Rust runner — no
  espeak-ng (GPL) bundled, no API. Needs the voice config + CMUdict
  catalog downloads too; the panel blocker names whichever is
  missing. Speed/pitch FX now uses each voice's real sample rate
  (English 22,050 Hz, Nara 24 kHz). Verified locally: real ONNX
  synthesis of "Hello, world! Welcome to my video." (2.2 s,
  non-silent) and a longer sentence Whisper transcribed back as
  "...this is a test of the English voice...". Unknown words fall
  back to suffix stripping, then letter spelling. Real-phone
  synthesis still owed.

## [0.2.5] — 2026-12-17

### Added
- AI Voice **speed (0.5–2.0x) and pitch (-6..+6 semitones) sliders**
  in the AI Voice panel. Applied after synthesis with FFmpeg core
  filters only (`atempo` for speed; `asetrate`+`aresample`+`atempo`
  for duration-preserving pitch) — present in every bundled FFmpeg
  including the plain-LGPL Android build, no librubberband needed.
  Honest fallback: if FFmpeg is unavailable or the FX step fails,
  the original synthesized WAV is added and the status says speed/
  pitch was not applied. Final clip duration is probed from the
  processed WAV, never guessed.

## [0.2.4] — 2026-12-17

### Fixed
- Release packaging so the v0.2.3 additions actually attach.
  **v0.2.3 attached no APK, no AAB, no AppImage and no Linux
  .deb/tarball** (14 assets only): the AppImage desktop entry used
  the unregistered category `Editor`, failing the Linux job, and
  the Android artifact preserved `flutter-apk/` + `bundle/release/`
  subfolders that the release rename missed. Categories are now
  `AudioVideo;Video;`, the APK/AAB are staged flat before upload,
  the release job also pulls them out of any subfolder, warns
  loudly if APK/AAB/AppImage are missing, and SHA256SUMS covers
  the renamed `mm-cut-android-<tag>.apk`/`.aab`. No app behaviour
  change.

## [0.2.3] — 2026-12-17

### Added
- Android **App Bundle** (`mm-cut-android-<tag>.aab`) in releases
  for Play Store upload; same signing as the APK (debug-signed
  until the owner keystore secret is set — not store-ready yet).
- Linux **AppImage** (`mm-cut-linux-<tag>-x86_64.AppImage`) with the
  full bundle + sidecars; appimagetool 1.9.1 pinned and SHA-256
  verified in CI. Host still needs GTK 3 runtime libraries (same
  deps as the .deb). No app behaviour change.

## [0.2.2] — 2026-12-17

### Changed
- Windows/Linux packages now bundle a **pinned** BtbN FFmpeg LGPL
  static build (`n8.1.3-1018-g945159fc5b`, release
  `autobuild-2026-11-30-12-45`) instead of floating `latest`;
  CI verifies each archive against the release `checksums.sha256`
  and fails on mismatch. Month-end autobuilds are kept upstream
  for two years. No app behaviour change.
- Roadmap status corrected to match shipped features (project
  save/load, photo/audio, platform releases).

## [0.2.1] — 2026-12-17

### Fixed
- CI test failure that blocked the v0.2.0 release assets (no APK was
  attached to v0.2.0): the home rename/delete widget test dragged an
  unqualified `find.byType(ListView)`, which became ambiguous when
  home gained the horizontal templates rail next to the vertical
  page list. The test now drags the outer list explicitly and scopes
  the rename field to its dialog (the new project search field made
  the old `.last` TextField finder fragile). No app behaviour change;
  v0.2.1 carries the full v0.2.0 UI/UX redesign.

## [0.2.0] — 2026-12-17

### Changed
- Systematic UI/UX redesign on a design system
  (`lib/ui/design_system.dart`): spacing 4/8/12/16/24, radius
  8/12/16/20, type scale, >=48px touch targets, AA-contrast text
  in light and dark, shared section header / tool button / empty
  state / status banner / progress row / snackbar components used
  by home, editor, panels, diagnostics and help.
- Home: clear hierarchy (New project primary, compact AI pack),
  templates as a horizontal rail, projects search + sort
  (newest/name/longest), responsive project grid on tablet/desktop.
- Editor: CapCut-style grouped bottom bar / side rail —
  Edit / Text / Audio / AI / Export (AI panel has Auto Caption /
  AI Remove / AI Voice sub-tabs; Audio is its own panel with
  voiceover, music, ducking and beats), bottom-sheet style tool
  panel with drag handle + swipe-down close on phones, timeline
  zoom in/out, readable clip labels and playhead.
- Consistent empty/loading/error/success states and progress;
  semantics labels on grouped tools; verified no overflow at
  360x740, 390x844, 844x390, 800x1280 and 1280x800 in light/dark
  at text scale 1.0 and 1.3 (widget tests + screenshots).

## [0.1.39] — 2026-12-16

### Added
- Diagnostics screen (home → စစ်ဆေးရန်): actually runs every
  sidecar with a harmless probe (--help/-version) so link errors
  (Android CANNOT LINK) show immediately, checks FFmpeg filters +
  H.264 encoder, installed models and app storage, and copies a
  plain-text report for bug reports.
- One-tap AI pack install on home + diagnostics: freecoco ASR +
  vocab, u2netp and Nara Shoon (~207 MB) sequentially with overall
  progress; already-installed models are skipped and a failure
  resumes where it left off.
- Burmese help sheet on first launch (5 CapCut-easy steps) and
  from the home help button.

## [0.1.38] — 2026-12-16

### Added
- freecoco Burmese ASR is the new default Auto Caption engine
  (`mm-cut-asr` ONNX sidecar, VAD chunks ≤10 s, timestamped cues).
  Model + vocab pinned from mm-speech models-v1 (Apache-2.0;
  freococo myanmar_asr, thura2 ONNX export, fp16 by Mm Speech).
  Mm Speech M0 spike on real human Burmese: CER 1.50% vs Whisper
  fine-tune base 78%. Whisper models remain for English/multilingual.

## [0.1.37] — 2026-12-16

### Added

- Voiceover recording (Android): Record button in the audio
  section records the microphone (runtime RECORD_AUDIO
  permission) to a 44.1kHz WAV and adds it as a voice track at
  the playhead, with elapsed timer and waveform. Desktop/web
  honestly report recording is Android-only in this build —
  Import voice works everywhere.
- Music auto-ducking in export (on by default, toggle in the
  audio section): music is sidechain-compressed by voice tracks
  (FFmpeg `sidechaincompress`) and pulled to 25% under caption
  cues (volume envelope), so speech stays clear.
- Beat markers: Detect beats on a music track runs simple
  energy-onset detection (WAV parsed directly, other formats
  decoded by FFmpeg; web honestly unavailable). Markers show on
  a Beats strip under the timeline, persist in the project, and
  Snap split to beat moves the playhead to the nearest beat
  (loop-aware) and splits there. Quiet/legato music may yield
  no markers — reported, never faked.

## [0.1.36] — 2026-12-16

### Added

- Home screen (CapCut-style): the app now opens on Projects —
  New project button, project list with thumbnail (first clip),
  name, clip count / duration / aspect / updated time, and
  open / rename / delete. Every project autosaves from the
  editor into the library (`projects/<id>.json`, atomic writes);
  back button flushes the save before returning home. The
  v0.1.35 single autosave draft migrates into the library as
  "Restored draft" on first launch. Web projects are
  session-only and labelled as such.
- 6 one-tap templates on home and in the editor Edit panel:
  TikTok Captions, YouTube Vlog, Square Promo, Karaoke Sing,
  Cinematic, Photo Slideshow — each sets aspect + resolution,
  caption style + burn-in, fit mode, clip filter / transition /
  animation, an editable sample title, and adds its bundled
  music loop (native only; web honestly skips the loop file).
  Everything stays editable; user text/music is never replaced.
- Blank projects are valid (empty timeline with Add-clip prompt);
  project decode no longer rejects zero clips.

## [0.1.35] — 2026-12-16

### Added

- Export presets — one tap sets aspect + resolution:
  TikTok / Reels 9:16 1080×1920, YouTube 16:9 1920×1080,
  Square 1:1 1080×1080.
- Export saves to the phone gallery automatically on Android
  (MediaStore `Movies/Mm Cut`, no permission on Android 10+;
  `WRITE_EXTERNAL_STORAGE` maxSdk 28 for older), with a Share
  button (system share sheet via FileProvider) and Open folder
  after export. Export files are timestamped so repeats never
  overwrite earlier videos. Desktop shows the file path and
  opens the containing folder.
- Autosave draft: every edit is saved (debounced, atomic write)
  to the app files dir and restored on next launch with a
  "Draft restored" notice and a Clear draft button. Media stays
  referenced by path. Web autosave is honestly unavailable.

## [0.1.34] — 2026-12-16

### Fixed

- Phone (v0.1.33 test): AI Voice (and matting) died with
  CANNOT LINK EXECUTABLE — `libmm_cut_tts.so` could not locate
  the `basic_ostringstream` vtable in the staged
  `libc++_shared.so`. The ort prebuilt was built with a
  different NDK than the CI runner's, so its shared STL lacked
  symbols the prebuilt references. libc++ is now static-linked
  into the Android ONNX runners (`ORT_CXX_STDLIB=""` stops
  ort-sys linking `c++_shared`; whole-archive
  `libc++_static.a` + `libc++abi.a`), no `libc++_shared.so` is
  staged, and CI fails if any sidecar NEEDs it or has
  undefined libc++ (`__ndk1`) symbols.
- Landscape phones: the preview status line overlapped the
  play pill; it now only shows when the screen is at least
  600px tall as well as wide.

## [0.1.33] — 2026-12-15

### Fixed

- CI: Android sidecars NEEDED check failed — mm-cut-matting
  (and tts) need `libc++_shared.so` (ort prebuilt shared STL).
  Whisper/FFmpeg are now static system-only. The NDK
  `libc++_shared.so` is now staged into jniLibs alongside the
  sidecars (same nativeLibraryDir, linker resolves it at exec)
  and allowlisted in the NEEDED check. **Honest note: the
  v0.1.32 APK therefore shipped without the Android sidecars,
  so export/AI still could not run on phone in that build.**

## [0.1.32] — 2026-12-15

### Fixed

- Phone (v0.1.31 test): model download worked, but auto captions
  failed with CANNOT LINK EXECUTABLE (whisper dynamic libs),
  export failed (relative output path, unwritable cwd on
  Android), and AI voice could not find its model (relative
  model path). Whisper Android build is now fully static
  (GGML_STATIC + static STL) with a CI NEEDED-libs check;
  export/voice/model paths are absolute app directories;
  FFmpeg error messages show the stderr tail, not the banner.

## [0.1.31] — 2026-12-15

### Fixed

- CI: Android FFmpeg cross-build failed — NDK 27 ships no
  `aarch64-linux-android24-ar`/`-nm` wrappers. Configure now
  passes `--ar/--nm/--ranlib/--strip` pointing at the LLVM
  binutils. **Honest note: the v0.1.30 APK therefore shipped
  without the Android sidecars (FFmpeg/whisper/ONNX), so
  export and AI jobs still could not run on phone in that
  build**; v0.1.31 is the first build intended to include them.
- CI: Windows/Linux FFmpeg download 404 — BtbN moved to the
  `FFmpeg-Builds` org and its `latest` assets briefly 404
  while the daily release republishes. URL updated and both
  downloads now retry with backoff.

## [0.1.30] — 2026-12-15

### Fixed

- Android model downloads failed with `SocketException: Failed
  host lookup` — the manifest had no `INTERNET` permission.
  Added `INTERNET` + `ACCESS_NETWORK_STATE`; download errors are
  now friendly Burmese+English (check connection/VPN, retry)
  with the raw detail kept small.
- Android export said "ffmpeg was not found" — FFmpeg was not
  bundled. CI now cross-builds pinned FFmpeg 7.1.1 (SHA-256
  verified, plain LGPL: no libx264, native mpeg4/aac) for
  arm64-v8a with the NDK and stages it as jniLibs
  `libffmpeg.so`/`libffprobe.so`; the locator already checks
  `nativeLibraryDir`. License ships in APK assets
  (`ffmpeg-LICENSE.txt`, LGPLv2.1). This build has no
  libfreetype/libass, so `drawtext` text/sticker overlays and
  `subtitles` caption burn-in are dropped on Android with an
  honest warning instead of failing the export; basic export,
  caption audio extraction, thumbnails and waveforms work.
- Phone UI overlap/clipping: CapCut-like layout — large preview
  (~42% height) with small aspect-chip overlay and compact play
  controls, compact timeline (56px clips), tool panel fills the
  lower section with its own scroll and a close button (bottom
  tool bar stays visible), floating dismissible snackbars inset
  clear of panel content.

## [0.1.29] — 2026-12-15

### Changed

- UI/UX polish: dark professional editor theme by default
  (near-black stage, teal accent) with light mode via top-bar
  toggle; prominent Export button; phone bottom tool bar and
  desktop side rail (Edit / Captions / Auto Caption / AI Remove /
  AI Voice / Export) replacing tool chips; panel headers with
  Burmese hints; timeline time ruler, Video track label, playhead
  line, Add clip button and clearer selected clip; pill play
  controls; friendly Burmese+English empty states; 44px touch
  targets. All existing functionality kept, no fake features.
- Version aligned at 0.1.29.

## [0.1.28] — 2026-12-15

### Added

- Burmese auto-caption models pinned + installable (hosted on the
  `models-v1` release): Whisper Burmese base q5
  (`ggml-burmese-base-q5_0.bin`, 55,295,450 B, SHA-256 verified;
  myandev/Whisper-Base-ASR fine-tune, Apache-2.0, base model
  OpenAI Whisper MIT) as the recommended/default Burmese caption
  model, and Whisper Burmese small q5
  (`ggml-burmese-small-q5_0.bin`, 175,209,680 B;
  thantzinphyo/Whisper-Small-ASR, Apache-2.0) as the quality
  option. Caption panel gained a model picker (Burmese base q5 +
  Burmese language preselected). Honest smoke note 2026-12-15:
  small q5 transcribed a 2.15s synthesized Burmese sample exactly,
  base q5 near-exact (one syllable off); real human speech is
  untested and captions stay editable. Stock Whisper base/small/
  turbo Burmese all smoke-tested unusable the same day.
- Version aligned at 0.1.28.

## [0.1.27] — 2026-12-15

### Fixed

- Burmese AI voice (TTS) sidecar: encoder outputs are now matched
  by name and `durations` is read as int64 repeat counts (it is
  `tensor(int64) [1,tokens]`, not f32). Extracting every output
  as f32 made the shipped sidecar fail with "Cannot extract
  Tensor<f32> from Tensor<i64>" on its first real run
  (v0.1.26 smoke). Model/G2P were already proven separately.
- Version aligned at 0.1.27.

## [0.1.26] — 2026-12-15

### Fixed

- Linux CI jobs (app build, whisper sidecar, ONNX sidecars) pinned
  to `ubuntu-24.04`: binaries built on `ubuntu-latest` (glibc 2.43)
  failed to start on Ubuntu 24.04 LTS (glibc 2.39) with
  `GLIBC_2.43 not found` — verified against the v0.1.25 Linux
  sidecars. Windows/macOS/Android unaffected.

### Added

- Whisper small model pinned and installable (ggml-small.bin,
  487,601,967 B, SHA-256 verified firsthand, MIT) as the
  better-Burmese caption option; base stays the default download.
  Honest note: base Burmese captions smoke-tested 2026-12-15 as
  unusable garbage output, small Burmese quality not yet verified,
  captions always editable (docs/ai-models.md).
- Version aligned at 0.1.26.

## [0.1.25] — 2026-12-15

### Added

- Bundled music library: 8 license-free procedural loops (Calm
  Pad, Upbeat Pluck, Lo-fi Chords, Bright Arp, Deep Pulse,
  Morning Bells, Focus Drone, Happy Strum) synthesised on-device
  from chord recipes into a cache WAV on first use and added as
  a looping music track. No download and no copyrighted audio;
  honest label in the UI — simple synth loops, not studio
  recordings. Note tails wrap the loop end so `-stream_loop`
  repeats seamlessly; peak-normalised, deterministic render.
- Signing prep (docs/signing.md): Android release signing wired
  via gitignored `android/key.properties` or
  `MM_CUT_KEYSTORE_*`/`MM_CUT_KEY_*` env vars; CI decodes the
  `ANDROID_KEYSTORE_BASE64` secret when present and otherwise
  warns that the APK is debug-signed. Windows setup.exe and
  macOS DMG remain unsigned/not notarized — documented with the
  exact steps and checklist, not claimed as signed.
- Version aligned at 0.1.25.

### Added (0.1.24)

- Free keyframes per clip: 2+ points (add at playhead, select,
  delete, clear) with scale (0.25-3x), position X/Y (-1..1 of
  frame) and opacity (0-1) sliders; values interpolate linearly
  in preview (transform + opacity) and export (oversized black
  pad + `scale(eval=frame)` + animated `crop`; constant opacity
  via `colorchannelmixer`, varying opacity via exact `geq`
  multiply, slower). Applied after the zoom preset; text/sticker
  overlays stay fixed. Split keeps the interpolated boundary
  value on both halves; keyframes persist in `.mmcut.json` +
  undo/redo. Honest routing: keyframed export/split build
  Dart-side until the Rust bridge schema grows (Rust chain
  helper mirrors the format). Extreme offset+shrink clamps at
  the export canvas edge.
- All four Nara Mini v1 Burmese voices pinned + installable:
  Thazin (173,128,771 B), Ko Banyar (173,125,747 B) and
  Htet Myat (173,127,303 B) downloaded and SHA-256-verified
  against upstream `SHA256SUMS` like Shoon (Apache-2.0, NOTICE
  attribution preserved; see docs/ai-models.md). Synthesis
  smoke still not run in the dev VM — stated, not faked.
- Version aligned at 0.1.24.

- Multi-track audio: import multiple music/voice tracks, each with
  its own volume (0-200%), start offset on the timeline and loop
  toggle; export mixes them over clip audio with `amix
  normalize=0` + `adelay` per track (tracks starting past the
  timeline end are dropped). Voice import starts at the playhead.
  Legacy single background-music projects migrate into the list.
  Tracks persist in `.mmcut.json` + undo/redo. Honest routing:
  multi-track plans build Dart-side until the Rust bridge schema
  grows (Rust chain helper mirrors the format).
- Karaoke captions: whisper now runs `-ojf` (full JSON) and token
  offsets group into real word timings on each cue (never invented;
  cues without token data stay plain). New Karaoke caption style;
  burn-in writes ASS with `\k` word-highlight sweep when word
  timing exists, SRT otherwise. Word timings persist in projects.
- Version aligned at 0.1.23.
- Decoded video playback preview (`video_player` 2.10.1, pinned):
  the preview plays the real clip under the playhead through the
  platform decoder (Android/iOS/macOS), synced on play/pause,
  scrub and clip change, with clip speed and volume applied
  (preview volume caps at 100%; export gain still reaches 200%).
  Windows/Linux have no official `video_player` implementation
  and web cannot open local file paths, so those fall back to
  the FFmpeg thumbnail preview with the reason shown; demo,
  photo, freeze-frame and reversed clips fall back the same way.
  Playhead clip lookup now honours transition overlaps.

- Android sidecars (arm64-v8a): CI cross-builds whisper-cli (NDK
  CMake) + ONNX matting/TTS runners (cargo aarch64-linux-android)
  and packages them as jniLibs `lib*.so`; `extractNativeLibs=true`
  + `nativeLibraryDir` platform channel let the locator exec them.
  APK is now arm64-only. Honest status: workflow + code landed,
  first tag CI run and real-device SELinux exec still unverified;
  APK ships without sidecars if the sidecar job fails.
- FFmpeg bundling decision implemented for Windows/Linux: BtbN
  LGPL static build downloaded in CI into `sidecars/` (license file
  included). LGPL builds lack libx264, so export now probes
  `ffmpeg -encoders` and adapts to libopenh264, else native mpeg4.
  macOS/Android keep user-installed FFmpeg (no redistributable LGPL
  static build chosen yet) — see docs/building.md.
- Version aligned at 0.1.22.

## [0.1.20]

### Added

- Caption style presets: Classic / Large yellow / Top white /
  Center cyan (size, colour, position). Burn-in passes the preset
  as ASS `force_style` to the `subtitles` filter; the preview
  caption approximates the same size/colour/position live.
- Silence auto-cut: FFmpeg `silencedetect` (threshold -35 dB,
  minimum-silence slider 0.3-2s) over the selected clip's trim
  window, a keep/remove suggestion with 0.15s padding, and Apply
  splits the clip into its non-silent pieces (undo restores).
  Honest limits: threshold-based, so quiet speech below -35 dB
  counts as silence; all-silent clips are left unchanged.
- Noise reduction toggle per clip: FFT denoise (`afftdn`) in the
  export audio chain; preview shows a badge (no audio playback).
- Basic keyframe animation preset per clip: Zoom in / Zoom out
  slow zoom across the clip (export `zoompan` 1.0<->1.5, preview
  scale). Preset only — free keyframes are not in yet.
- All four persist in `.mmcut.json` projects and undo/redo, with
  Rust mirror + FRB regen. Verified by unit tests and a real
  FFmpeg smoke (tone/silence/tone detected and cut to ~2.3s,
  zoom + afftdn + styled burn-in export probed).
- Version aligned at 0.1.20 (app + Rust crate + ONNX runner crate).

## [0.1.19]

### Added

- Transitions between clips: Fade / Dissolve / Slide with a
  0.1-2s length, rendered in export as a pairwise
  `xfade` + `acrossfade` chain (plain cuts stay concat). The
  overlap shrinks total timeline duration; clip start times,
  playhead clip selection, caption timing and the background-music
  trim all use the adjusted timeline. Overlaps clamp to 90% of
  the shorter side so a transition never eats a whole clip, and
  splitting inside an overlap is refused. Preview shows the
  incoming clip during an overlap (no blended preview yet).
- Stickers: emoji presets or custom text per clip, burned into
  export with `drawtext` at top-right/top-left/bottom-right/
  center, shown in preview. Honest limit: emoji glyphs in export
  depend on the system colour-emoji font; plain text always
  renders.
- Text templates (basic): Title / Day vlog / Quote / Thanks /
  Subscribe presets that set the clip text overlay for editing.
- Freeze frame: hold the first frame of the trim window for
  0.5-10s, silent in export (music can cover it); split halves
  the freeze length.
- Transitions/stickers/freeze persist in `.mmcut.json` projects
  and undo/redo, with Rust mirror + FRB regen. Verified by unit
  tests (duration math, xfade offsets, music trim) and a real
  FFmpeg smoke (fade + slide + sticker + freeze, joined duration
  6.5s as calculated).
- Version aligned at 0.1.19 (app + Rust crate + ONNX runner crate).

## [0.1.18]

- Preview rendering: the preview frame now reflects the clip under
  the playhead — photo clips show the real image file, video clips
  their real FFmpeg thumbnail frame (honest placeholder otherwise),
  rotate/flip, filter presets via a colour matrix approximating the
  export `eq`/`colorbalance`/`hue` chain, fade in/out opacity,
  per-clip text overlay, and the caption cue at the playhead.
  Speed/volume/reverse cannot be seen/heard in a still preview, so
  they show as badges. Honest limit: preview approximates export
  (no decoded video playback yet); export is the reference render.
- Rust mirror for photo clips, background music, rotate/flip and
  reverse (timeline + export plan parity with Dart) with FRB
  bindings regenerated; the bridge no longer routes those features
  to the Dart fallback.
- Version aligned at 0.1.18 (app + Rust crate + ONNX runner crate).

## [0.1.17]

### Added

- Photo import: still image clips (jpg/png/webp/gif) looped in
  export (`-loop 1`) for an editable display duration (0.5-60s,
  default 3s — a user choice, not a probed value), with generated
  silence in their audio slot; split halves the duration.
- Background music: import an audio file, mixed under clip audio in
  export (`amix normalize=0`, looped to cover the timeline, trimmed
  to its length) with a 0-200% volume slider and remove button.
- Rotate (0/90/180/270, transpose) and flip H/V per clip in export,
  applied before fit/crop so the frame math stays correct.
- Reverse clip: trim window plays backwards in export
  (`reverse`/`areverse`). Honest limit: FFmpeg buffers the whole
  window in memory, so long clips are heavy (UI says so).
- Photo/music/orient/reverse persist in `.mmcut.json` projects and
  undo/redo. These features route through the Dart core until the
  Rust mirror + FRB regen lands (bridge falls back instead of
  dropping them). Verified by unit tests + a real FFmpeg smoke
  (photo + rotated/flipped/reversed video + music, 3.0s output).
- Transitions (xfade) deliberately deferred: the export graph is
  concat-based; xfade needs a pairwise chain that shrinks total
  duration and desyncs captions/music trim — needs its own design
  pass, not bolted on.
- Version aligned at 0.1.17 (app + Rust crate + ONNX runner crate).

## [0.1.16]

### Added

- Silent-clip export: import probing now reports audio presence
  (ffprobe streams, MP4/MOV `hdlr` handler scan, WAV = audio; unknown
  stays unknown and assumes audio). Clips without audio contribute
  generated silence (`anullsrc`, trimmed to timeline duration incl.
  trim/speed) in the export graph, so silent + audio multi-clip
  concat works. Dart + Rust core + FRB bindings regenerated.
- Caption burn-in: Export panel toggle burns cues into the video
  (`subtitles` filter from a temp SRT written at export, after
  concat, styled white-on-outline). Honest limits: system font
  (Burmese glyphs depend on installed fonts), native only (web
  cannot write the SRT or run FFmpeg), no cues = export blocked
  with a clear message while the toggle is on.
- Project save/load (`.mmcut.json` via file picker): timeline clips
  (trims/effects/audio presence), caption cues, aspect/export
  settings. Media is referenced by path only, never embedded;
  foreign/corrupt files are rejected with a readable reason.
- Undo/redo (AppBar buttons + Ctrl+Z / Ctrl+Shift+Z / Ctrl+Y):
  50-step project snapshots covering timeline/caption/settings
  edits (sliders record on release, text overlay on submit).
  Verified by unit + widget tests and a real FFmpeg smoke
  (silent + audio concat with burned captions, output has audio
  and full duration).
- Version aligned at 0.1.16 (app + Rust crate + ONNX runner crate).

## [0.1.15]

### Added

- Clip effects (export-affecting, Dart + Rust core + FRB bindings
  regenerated): per-clip speed 0.25x-4x (timeline duration and split
  mapping follow speed; export `setpts` + chained `atempo`), volume
  0-200% incl. mute (`volume`), filter presets None/Vivid/Warm/Cool/
  Mono (FFmpeg `eq`/`colorbalance`/`hue`), fade in/out video+audio
  (`fade`/`afade`), per-clip text overlay burned into export
  (`drawtext`, escaped), and export frame fill Fit (pad) vs Fill
  (crop). Edit panel sliders/chips/text field + Export panel fill
  picker. Verified by unit tests both sides and a real FFmpeg graph
  smoke (all effects combined, output duration follows speed).
  Honest limits: preview does not render effects yet (export does);
  text overlay uses FFmpeg's default font (Burmese glyph coverage
  depends on system fonts).
- Version aligned at 0.1.15 (app + Rust crate + ONNX runner crate).

## [0.1.14]

### Added

- Sidecars bundled into desktop packages: CI platform jobs now wait
  for the whisper/ONNX sidecar jobs and stage `whisper-cli`,
  `mm-cut-matting` and `mm-cut-tts` (plus ONNX Runtime shared libs)
  into `sidecars/` inside the Windows zip + setup.exe, Linux tar.gz
  + .deb, and macOS zip + DMG (`Contents/MacOS/sidecars/`), exactly
  where the in-app locator looks — no separate sidecar download
  needed. Separate `mm-cut-sidecars-<os>-<tag>.zip` /
  `mm-cut-onnx-<os>-<tag>.zip` assets are still attached. If a
  sidecar job fails, the desktop package still ships (with a CI
  warning) instead of being skipped. `build-onnx-runner` now also
  builds/packages `mm-cut-tts`. Android bundling still pending the
  jniLibs route (see docs/sidecars.md) — panels stay honest there.
- Version aligned at 0.1.14 (app + Rust crate + ONNX runner crate).

## [0.1.13]

### Added

- Nara Mini TTS inference wired in `mm-cut-tts` (ort feature):
  reads the `.nara` package (encoder/decoder ONNX + voice.json),
  phoneme-vocab tokenization, length-bucketed style selection,
  encoder → duration expansion → decoder → real 24 kHz WAV.
  Raw Burmese text now synthesizes: Nara's frontend is ported to
  pure-std Rust (`tools/mm-cut-onnx-runner/src/g2p.rs` + generated
  `g2p_data.rs`): normalization, syllable G2P, 85-entry exceptions
  lexicon, 1,219 mined voicing/schwa rules, Burmese number
  verbalization, name pronunciations, char mapping, and upstream
  speech splitting (≤200-char pieces, 0.2 s gaps, 508-token limit).
  Verified against upstream Python outputs on sample sentences.
  English words use a small built-in lexicon + letter spelling
  (upstream delegates to Misaki/eSpeak, unavailable in a
  self-contained sidecar); name phonemes are emitted directly.
  Nara Mini v1 frontend is Apache-2.0 (Nara contributors; Kokoro /
  VoxCPM2 attribution preserved in source headers + docs).
  Synthesis smoke still pending the ort sidecar build.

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
- Version aligned at 0.1.13 (app + Rust crate + ONNX runner crate).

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
