# Mm Cut export — honest status + VN benchmark

Last updated: 2026-12-26. Numbers below are from code evidence, not
marketing. Phone-measured cells stay `TBD-phone` until the checklist
at the bottom is run on a real device and the results are filled in.

## What is proven today

- **1080p30 is the current proven export path**: 1080×1920 (9:16) /
  1920×1080 (16:9) / 1080×1080 (1:1) at 30 fps, 8000 kbps video +
  AAC 192k, via the core-generated FFmpeg plan
  (`lib/core/core_service.dart`, mirrored in `rust_core/src/export.rs`).
- **No watermark, ever** (`ExportSettings.watermark => false` in Dart
  and Rust), and no paywall on export or the AI tools.
- **Burmese edge**: on-device Burmese auto-captions (freecoco fp16)
  and Burmese AI voice — the thing VN/CapCut stock builds do not do
  for Myanmar users. Caption accuracy on real speech is still
  phone-measured work, not a claim.
- Preview **approximates** export (chroma/mask/filter previews are
  approximations; export is the reference render). The Windows MSIX
  package is experimental and **self-signed**.

## What is new and NOT phone-proven yet

- **Frame-rate picker 24 / 30 / 60 fps** (Export panel). The plan
  builders clamp fps to 1–120 and emit `fps=N`, so 24/60 are real
  encoder paths, saved per project (`exportFps`, old projects
  default to 30). 60 fps encode time/heat on a phone: unproven.
- **4K tier**: 2160×3840 (9:16) / 3840×2160 (16:9) / 2160×2160 (1:1).
  Both plan builders accept arbitrary even dimensions and pass them
  to FFmpeg `scale=W:H` + libx264 with no size clamp, so 4K is a real
  path, not a fake chip. Bitrate scales up from the 8000 kbps
  1080p30 baseline (1080p60 → 16000 kbps, 4K30 → 32000 kbps, 4K60
  capped at 45000 kbps). Unproven on phone: encode time, heat,
  memory (zoompan pre-scales 2×), and the bundled-encoder fallbacks
  (libopenh264 / native mpeg4 when libx264 is absent) at 4K sizes.
  4K also adds no detail beyond the source clips.
- Resolution chips are now short-side tiers showing the actual
  frame size. This fixes the old height-chip confusion where
  "1920p" meant 1080×1920 in 9:16 but 3412×1920 in 16:9.

Honest claim wording (use this, not "4K60 free"):

> Mm Cut exports 1080p30 with no watermark and no paywall, plus
> Burmese auto-captions and Burmese AI voice on-device. 4K and
> 60 fps export options are available but device-dependent and not
> phone-proven yet. VN offers proven free 4K60; Mm Cut does not
> claim that today.

## Benchmark table

VN column: competitor-audit source (2026-12-26). Mm Cut (code)
column: this repo. Mm Cut (phone) column: fill from the checklist.

| | VN (audit source) | Mm Cut (code) | Mm Cut (phone) |
|---|---|---|---|
| Max resolution | 4K free | 4K tier: 2160×3840 / 3840×2160 / 2160×2160, unproven on phone; proven 1080×1920 / 1920×1080 | TBD-phone |
| FPS | 60 free | 24/30/60 picker; proven 30, 60 unproven on phone | TBD-phone |
| Video bitrate | not in audit source | 8000 kbps @1080p30 baseline, scales up, cap 45000 kbps @4K60; AAC 192k | TBD-phone (actual file size) |
| Watermark | none | none, ever (`watermark => false`) | TBD-phone (confirm in output) |
| Subscription / paywall | core free | Pro-style features free, no paywall | — |
| Burmese auto-caption | none (stock) | freecoco fp16 on-device | TBD-phone (accuracy note) |
| Burmese AI voice | none (stock) | on-device Burmese voices | TBD-phone |
| Export time, 60 s clip 1080×1920@30 | — | not measured | TBD-phone (sec + MB) |
| Export time, 60 s clip 1080×1920@60 | — | not measured | TBD-phone (sec + MB) |
| Export time, 60 s clip 4K (2160×3840@30) | — | not measured | TBD-phone (sec + MB, or failure) |
| Export time, 60 s with caption burn-in | — | not measured | TBD-phone (sec) |
| Heat/battery, 2 exports back-to-back | — | not measured | TBD-phone |

## Phone checklist (fills the TBD-phone cells)

Use the same 60-second source clip for every row; note phone model,
app version, and whether the source itself is 30 or 60 fps.

- [ ] Export 1080×1920@30 — time, file size, plays in gallery, share works
- [ ] Export 1080×1920@60 — time, file size, smoothness vs source, heat
- [ ] Export 2160×3840@30 (4K tier, 9:16) — completes or fails (exact
      error), time, file size, heat/battery, gallery playback
- [ ] Export 3840×2160@30 (4K tier, 16:9) — same notes
- [ ] Only if 4K30 passes: 4K@60 — same notes (expect slow/hot)
- [ ] 720p/1080p/4K chip labels show the actual frame size in all
      three aspects; switching aspect keeps the tier (1080×1920 ↔
      1920×1080, never 3412×1920)
- [ ] Old project (saved before this change) opens at 30 fps with
      its exact old frame size; tapping a tier normalizes it
- [ ] Caption burn-in export time; Burmese glyphs correct in output
- [ ] No watermark in any output; audio present and in sync
- [ ] Two exports back-to-back — heat/battery note
- [ ] Windows MSIX: install on real Windows, note the self-signed
      warning steps (unchanged by this batch)

When 4K and/or 60 fps pass on a real phone, update this file and
the README claim wording with the measured numbers and phone model,
and drop the "not phone-proven" label only for what actually passed.
