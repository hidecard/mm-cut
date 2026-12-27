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
- [x] Photo/audio import (photo clips v0.1.17, music/voice tracks v0.1.23)
- [x] FFmpeg export execution with real progress + cancellation (native;
      uses installed FFmpeg — bundled binary waits on the LGPL/GPL
      licensing choice in docs/building.md; web honestly unavailable)
- [x] Project save/load (JSON), undo/redo (v0.1.16; library v0.1.36)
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
- [x] Bundle whisper sidecar into desktop/Android packages
- [ ] Verify in-app transcription on a real device (phone test owed)
- [ ] Whisper / sherpa-onnx inference in the Rust core
- [x] Burmese + English, word-level timing (Whisper -ojf + freecoco CTC phrase timing v0.4.0), editable cues, caption styles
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
- [x] Smoke-verify matting end-to-end + CI ort build
- [ ] In-app removal on a real device (phone test owed)
- [ ] MediaPipe selfie segmentation for live preview
- [ ] ONNX matting (e.g. MODNet) for quality export
- [x] Replace with image/video background for chroma/mask clips
      (v0.7.0 export compositing); color/blur + edge feathering remain

## Stage 5 — AI voice (on-device, Burmese first)

- [x] Offline Burmese TTS models pinned: all 4 Nara Mini v1 voices
      (Apache-2.0, verified download + SHA-256; MMS-TTS stays CC BY-NC
      personal-testing only). Other 3 Nara voices pin after own
      verification. No official Burmese Piper voice exists.
- [x] Text normalization (Burmese punctuation/digits), TTS runner
      abstraction, voice-WAV → timeline clip plan, gated UI panel;
      synthesis smoke test not run (no ONNX TTS runner in dev VM)
- [x] Verify `ort` TTS inference + bundle ONNX TTS sidecar
- [x] AI voice speed (0.5–2.0x) + pitch (-6..+6 st) sliders (v0.2.5,
      FFmpeg atempo/asetrate core filters, honest fallback)
- [x] English voice: Piper LJ Speech (public domain) + CMUdict
  phonemization in the Rust runner, no espeak-ng (v0.2.6)
- [ ] In-app synthesis on a real device

## Stage 6 — Editor depth

- [x] Clip speed 0.25x-4x, volume/mute, filter presets
      (Vivid/Warm/Cool/Mono via FFmpeg eq), fade in/out (video+audio),
      per-clip burned-in text overlay, frame fill pad/crop — all
      export-affecting and FFmpeg-smoke-verified (v0.1.15); preview
      renders them approximately (v0.1.18)
- [x] Caption burn-in (subtitles filter, v0.1.16); caption style
      presets size/colour/position, preview + force_style (v0.1.20)
- [x] Preview rendering (v0.1.18): photo image / video thumbnail
      frame, rotate/flip, filter colour matrix, fade opacity, text
      overlay, caption at playhead; speed/volume/reverse as badges.
      Approximation — export is the reference render
- [x] Decoded playback preview (v0.1.22): platform decoder
      (video_player, Android/iOS/macOS) synced to playhead/clip,
      clip speed/volume applied; Windows/Linux via media_kit/libmpv (v0.2.8); web and
      demo/photo/freeze/reverse fall back to thumbnail preview
      with the reason shown
- [x] Silence auto-cut (silencedetect suggestion + apply split,
      threshold-honest) and noise reduction (afftdn toggle) (v0.1.20)
- [x] Photo clips (looped still, editable duration), background
      music import + volume mix, rotate/flip, reverse clip (v0.1.17,
      export-verified; Rust mirror + FRB regen v0.1.18)
- [x] Transitions (v0.1.19): Fade/Dissolve/Slide pairwise
      xfade+acrossfade, overlap-adjusted total/captions/music;
      stickers (emoji/text drawtext + position), text templates
      (basic presets), freeze frame — export-verified, Rust
      mirror + FRB regen
- [x] Keyframes (basic): zoom in/out animation preset per clip
      (export zoompan, preview scale) (v0.1.20)
- [x] Free keyframes (v0.1.24): scale/position/opacity points per
      clip, linear interpolation in preview + export
      (scale eval=frame + animated crop + geq opacity)
- [x] All 4 Nara Mini v1 voices pinned (v0.1.24): Thazin,
      Ko Banyar, Htet Myat download+SHA-256 verified like Shoon
- [x] Project save/load JSON + undo/redo (v0.1.16); silent-clip
      silence insertion in export (v0.1.16)
- [x] Multi-track audio (v0.1.23): multiple music/voice tracks,
      start offset + volume + loop, amix/adelay export
- [x] Multi-track preview audio (v0.3.0): music + voice audible
      in preview synced to the playhead (offset/loop/volume,
      max 8 tracks), music ducked to 25% under voice/caption cues
      as an approximation of export sidechain/envelope ducking
- [x] App auto-update check + model update check (v0.3.2): GitHub latest-tag banner, platform asset link, disable switch, offline fail-silent; model SHA-256 re-verify + re-download stale.
- [x] Blended transition preview (v0.3.1): fade/dissolve opacity
      ramp + slide translate in preview over the same clamped
      overlap window as export xfade; outgoing clip from
      thumbnail/photo bytes (dissolve per-pixel exactness and
      moving outgoing video remain export-only)
- [x] Karaoke captions (v0.1.23): whisper -ojf word timing,
      ASS \\k burn-in
- [x] Music library (v0.1.25): 8 procedural synth loops
      generated on-device into cache (license-free, no download;
      simple synth, not studio recordings)
- [x] Signing prep (v0.1.25): Android keystore via
      key.properties/env + CI secrets with debug-signed warning
      fallback; Windows/macOS unsigned state documented in
      docs/signing.md (no certificate yet — not signed)

### Feature matrix vs CapCut basics (honest, v0.1.20)

| Feature | Status |
|---|---|
| Trim/split/delete/reorder | ✅ |
| Speed, volume/mute | ✅ export + decoded preview (vol ≤100%) |
| Filters, fade in/out, text overlay, pad/crop | ✅ export + preview approx |
| Captions edit + SRT + burn-in | ✅ |
| Auto caption / AI bg remove / AI voice | ✅ wired, model/sidecar dependent |
| Photo clips, background music, rotate/flip, reverse | ✅ export + preview |
| Transitions, stickers, text templates, freeze frame | ✅ export + preview blend/sticker (v0.3.1) |
| Keyframes | ✅ free scale/position/opacity (v0.1.24) + zoom preset |
| Silence auto-cut, noise reduction, caption styles | ✅ (v0.1.20) |
| Undo/redo, project save/load | ✅ |
| Multi-track audio | ✅ music/voice, offset+volume (v0.1.23) |
| Karaoke captions | ✅ word timing ASS burn-in (v0.1.23) |
| Bundled music library | ✅ 8 procedural loops (v0.1.25) |

## Stage 7 — Platform releases

- [x] Android APK + AAB, Windows installer, Linux DEB/tarball/AppImage (v0.2.4)
- [x] macOS DMG + web zip in releases
- [x] iOS unsigned CI build + zip asset (v0.4.0, --no-codesign)
- [ ] iOS/Android/Windows/macOS signing/notarization (owner keystore/certificates)
- [x] GitHub Releases with SHA256SUMS for every artifact


## v0.5.0 (2026-12-25)

- ✅ Effects expanded: 12 grouped/searchable filters, 9 xfade
  transitions, pan/pulse animations, 8 caption styles,
  13 text templates, 16 stickers, 12 project templates.
- ✅ One-tap update download (browser open, copy fallback).
- ✅ v0.6.0 chroma key, mask shapes, keyframe easing, caption cleanup; MSIX PNG-logo fix (CI proof pending)
- ⚠️ Windows MSIX: CI self-signed experimental; Store signing
  still owner-gated. Phone test + Android keystore still owed.

## v0.7.0 (2026-12-27)

- ✅ Export quality: 2160 (4K-height) tier labelled by actual
  dims, 24/30/60 fps, bitrate auto-scales with pixels × fps
  (clamped 1–60 Mbps), fps persisted in project JSON.
- ✅ SRT import (paste, append/replace): tolerant pure-Dart
  parser (BOM/CRLF/optional numbering/comma-or-dot ms/tags
  stripped/invalid blocks skipped), honest error on bad paste.
- ✅ Audio EQ presets (bass/voice/bright, FFmpeg equalizer) +
  single-pass loudnorm (-14 LUFS) on the final mix, persisted.
- ✅ PIP overlay: image/video, corner, 15–50% width, start/
  length window, export overlay+enable; audio not mixed,
  preview does not show it. Persisted.
- ✅ Chroma/mask background compositing over image/video
  (alpha kept, per-clip before concat/xfade); no background =
  v0.6 black. Preview badge-only. Persisted per clip.
- ✅ Bridge routing: plans with chroma/mask/background/PIP/
  EQ/loudnorm build Dart-side on native (Rust schema pending),
  never silently dropped.
- ⚠️ Phone test + Android keystore still owed; MSIX self-signed
  experimental; voice clone not faked.

## v0.8.0 (2026-12-27)

- ✅ UI/UX responsive refresh: CapCut-like home (hero CTA →
  templates rail → projects → AI/updates), project-name editor
  top bar (undo+redo always, labelled Export >=360px),
  decluttered phone timeline (Add/Split/Delete + labelled
  overflow) and panels (clip controls first, templates
  collapsed, export summary CTA, FFmpeg plan under Advanced),
  shared breakpoints 320/600/900/1200, panel width
  300/360/400, help/diagnostics width caps.
- ✅ No-overflow verified 320/360/390/landscape/tablet/desktop,
  light+dark, text scale 1.0/1.3; golden screenshots
  regenerated incl. 320px home + editor.
- ⚠️ No new features; phone test + Android keystore still
  owed; MSIX self-signed experimental; voice clone not faked.
