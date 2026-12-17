# AI models — no-API, on-device principle

Mm Cut's AI features (auto captions, background removal, AI voice) must work
**without any API**: no API key, no per-use fee, no upload, no account.

How: each feature uses an **open model file** that is

1. downloaded **once** (from a public file host, like any app asset),
2. verified by **SHA-256**,
3. cached in app storage,
4. run **fully offline on the user's device** after that.

Downloading a model file is not an inference API: nothing is sent to a
server when you edit, and the feature keeps working with no connection.
Models are never committed to this repo (see `.gitignore`).

## Candidate models

Sizes are approximate one-time downloads; final picks are verified in
stage 2/3/4/5 before shipping. The in-app catalog mirrors this table
(`lib/core/model_manager.dart`, `rust_core/src/models.rs`).

| Feature | Model | Size | License | Notes |
|---|---|---|---|---|
| Auto captions | Whisper Burmese base q5 (fine-tune) | 55,295,450 B | Apache-2.0 / MIT | **Pinned** (below); **recommended/default for Burmese** |
| Auto captions | Whisper Burmese small q5 (fine-tune) | 175,209,680 B | Apache-2.0 / MIT | **Pinned** (below); best Burmese quality, slower |
| Auto captions | Whisper base (multilingual) | 147,951,465 B | MIT | **Pinned** (below); English/multilingual (stock Burmese unusable, see notes) |
| Auto captions | Whisper small (multilingual) | 487,601,967 B | MIT | **Pinned** (below); multilingual, slower (stock Burmese unusable) |
| Background remove | U²-Net portable (u2netp, ONNX) | 4,574,861 B | Apache-2.0 / MIT | **Pinned** (below); salient-object matting |
| Background remove | MediaPipe selfie segmenter | ~1 MB | Apache-2.0 | Real-time preview |
| Background remove | MODNet portrait matting | ~13 MB | Apache-2.0 | Soft edges/hair for export |
| AI voice (Burmese) | Nara Mini v1 (Kokoro-based, 4 voices, per-voice ONNX packages) | ~173 MB each | Apache-2.0 | **All 4 voices pinned** (below) |
| AI voice (English) | Piper `en_US-ljspeech-medium` + CMUdict | ~64 MB + 3.6 MB | Public domain dataset / BSD-2-Clause dict | **Pinned v0.2.6** (SHA-256 in catalog; own CMUdict phonemizer, no espeak-ng GPL) |
| AI voice (Burmese) | Piper Burmese voice | — | — | No official Burmese Piper voice found (checked 2026-12-15); community checkpoint is CC BY-SA + unintelligible, not used |
| AI voice (Burmese) | Meta MMS-TTS `mms-tts-mya` | ~57 MB | **CC BY-NC 4.0** | **Non-commercial**: personal testing only, never the default in a public/commercial build |

## License rules

- Prefer MIT / Apache-2.0 models for anything bundled or offered by default.
- **MMS-TTS caveat:** Meta's MMS Burmese voice is CC BY-NC 4.0. It may be
  offered only as an explicitly-labelled personal/non-commercial option, or
  not at all. A public Mm Cut build must ship an Apache/MIT Burmese voice.
- GPL components (e.g. some FFmpeg builds with x264) need a deliberate
  decision before bundling: either comply with GPL for the distributed
  binary or use LGPL/platform encoders. Record the decision here when made.
- Every shipped model gets: name, version, source URL, SHA-256, license,
  and attribution in the release notes.

## Honest accuracy notes

- Stock Whisper Burmese is **not usable**: smoke tests 2026-12-15 on
  2.15s of synthesized Burmese speech (Nara TTS, `-l my`) gave
  mixed-script garbage (base), Devanagari garbage (small) and
  degenerate repetition (large-v3-turbo q5, not pinned). English
  base transcribed the JFK sample exactly.
- Burmese fine-tunes fix this on the same sample: thantzinphyo
  Whisper-Small-ASR (converted to ggml + q5_0 by Mm Cut) returned
  the **exact** transcript, myandev Whisper-Base-ASR q5_0 was
  near-exact (one syllable off). Caveat: one short synthesized
  sample — real human speech, dialects, noise and long audio are
  untested, so captions stay editable and need review.
- **freecoco Burmese ASR is the default since v0.1.38**: Mm Speech
  M0 spike on real human Burmese (FLEURS + OpenSLR-80, 17 clips
  ≤12 s) measured CER 1.50% for freecoco fp16 vs 78% for the
  Whisper base fine-tune. `mm-cut-asr` sidecar VAD-chunks at ≤10 s
  (longer clips degrade). Whisper stays for English/multilingual.
  Clean read speech only so far — noisy/dialect speech untested.
- Background removal edges (hair, fingers, held objects) will not match a
  green screen; preview uses the fast segmenter, export the quality matter.
- Offline Burmese TTS will sound less natural than cloud neural voices.
  That is the trade for free + offline + no API, and the UI says so.

## Pinned models (verified firsthand)

| Model | Source | Size | SHA-256 | License | Verified |
|---|---|---|---|---|---|
| freecoco ASR fp16 `freecoco-asr-fp16.onnx` + vocab | https://github.com/hidecard/mm-speech/releases/download/models-v1/freecoco-asr-fp16.onnx | 39,336,215 B (+60,989 B vocab) | `0c0a365e07eac0939c0a4f996fd6e9dcdbe456e48bdee13b6c213d5f9ae22e40` (vocab `5154e188dec1e665f0d6411f003ba91bbdf62757f45c5188f39d018e058a4e8e`) | Apache-2.0 (freococo myanmar_asr; thura2 ONNX export; fp16 by Mm Speech) | 2026-12-16: models-v1 assets verified live; M0 CER 1.50% human speech; default Burmese caption engine |
| Whisper base `ggml-base.bin` | https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin | 147,951,465 B | `60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe` | MIT (HF repo card) | 2026-12-15: downloaded, ggml magic checked, hashed; whisper.cpp built from source in the dev VM transcribed its JFK sample correctly with this exact file (English; Burmese speech not yet smoke-tested) |

| Whisper small `ggml-small.bin` | https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin | 487,601,967 B | `1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b` | MIT (HF repo card) | 2026-12-15: downloaded, ggml magic checked, hashed; multilingual option; stock Burmese smoke-tested unusable 2026-12-15 (use Burmese fine-tunes for Burmese) |

| Whisper Burmese base q5 `ggml-burmese-base-q5_0.bin` | https://github.com/hidecard/mm-cut/releases/download/models-v1/ggml-burmese-base-q5_0.bin | 55,295,450 B | `3ba2d84d5a512c4e391ec45cd50d07d14ffd4b48760e0ab06dd4fcdd3377319e` | Apache-2.0 (myandev/Whisper-Base-ASR fine-tune) / MIT (OpenAI Whisper base) | 2026-12-15: upstream safetensors downloaded, converted to ggml + q5_0-quantized by Mm Cut, hashed; whisper-cli smoke near-exact on 2.15s synthesized Burmese (human speech untested); recommended/default Burmese caption model |
| Whisper Burmese small q5 `ggml-burmese-small-q5_0.bin` | https://github.com/hidecard/mm-cut/releases/download/models-v1/ggml-burmese-small-q5_0.bin | 175,209,680 B | `bfe666fdb038b10f9ab7203d01e7d2861b68e0fd65c726eb458260f19720bb8f` | Apache-2.0 (thantzinphyo/Whisper-Small-ASR fine-tune) / MIT (OpenAI Whisper small) | 2026-12-15: upstream safetensors downloaded, converted to ggml + q5_0 by Mm Cut, hashed; whisper-cli smoke **exact** on 2.15s synthesized Burmese (human speech untested); quality option |
| U²-Net portable `u2netp.onnx` | https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx | 4,574,861 B | `309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8` | Apache-2.0 (U-2-Net LICENSE) / MIT (rembg LICENSE.txt) | 2026-12-15: downloaded, ONNX protobuf header checked, hashed, both licenses read firsthand; matting smoke test **not run** — no onnxruntime in the dev VM or its local package cache, stated plainly rather than faked |

| Nara Mini v1 voice `nara-mini-1-shoon.nara` | https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-shoon.nara | 173,121,142 B | `e31d74e809b4129d976c261105a8f9faa7c4cf772738c66f34d0e9cd0e978ce4` | Apache-2.0 (LICENSE read firsthand; NOTICE: Nara contributors, Kokoro by hexgrad, VoxCPM2 by OpenBMB — attribution must be preserved) | 2026-12-15: downloaded, size + SHA-256 match upstream `SHA256SUMS`, zip contains encoder.onnx/decoder.onnx/voice.json/manifest.json; synthesis smoke test **not run** — no ONNX TTS runner in the dev VM, stated plainly rather than faked |
| Nara Mini v1 voice `nara-mini-1-thazin.nara` | https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-thazin.nara | 173,128,771 B | `7a5ebd0fada86a1c603d644a1964b41602593a59d337ab2b5380fc26225854ea` | Apache-2.0 (same LICENSE/NOTICE as Shoon) | 2026-12-15: downloaded, size + SHA-256 match upstream `SHA256SUMS`, zip contains encoder.onnx/decoder.onnx/voice.json/manifest.json; synthesis smoke not run |
| Nara Mini v1 voice `nara-mini-1-ko-banyar.nara` | https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-ko-banyar.nara | 173,125,747 B | `dbddc4d0f17787ac4f29806d0c0a05317bc1560acaaf23f5fd56a25e65b31f73` | Apache-2.0 (same LICENSE/NOTICE as Shoon) | 2026-12-15: downloaded, size + SHA-256 match upstream `SHA256SUMS`, zip contains encoder.onnx/decoder.onnx/voice.json/manifest.json; synthesis smoke not run |
| Nara Mini v1 voice `nara-mini-1-htet-myat.nara` | https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-htet-myat.nara | 173,127,303 B | `e8eb76f4f08e5f5863ecb0153e7bde346e54b3eb5478c37c08ce4eb0a773a919` | Apache-2.0 (same LICENSE/NOTICE as Shoon) | 2026-12-15: downloaded, size + SHA-256 match upstream `SHA256SUMS`, zip contains encoder.onnx/decoder.onnx/voice.json/manifest.json; synthesis smoke not run |

Attribution: Nara Mini v1 by Nara contributors (Apache-2.0, https://naraaudio.app,
https://huggingface.co/YeeNyunn/nara-mini-v1), adapted from Kokoro (hexgrad,
Apache-2.0); voices developed using VoxCPM2 (OpenBMB, Apache-2.0). The
ported frontend source carries the same notice; modified files are marked
as changed per Apache-2.0 §4. Recommended display text: "Uses Nara Mini v1
by Nara contributors, a Kokoro-based Burmese and English speech model.
https://naraaudio.app — Licensed under Apache 2.0."; Burmese caption fine-tunes: myandev/Whisper-Base-ASR and thantzinphyo/Whisper-Small-ASR (Apache-2.0), base models OpenAI Whisper (MIT), ggml conversion + q5_0 quantization by Mm Cut, hosted on the Mm Cut models-v1 release; OpenAI Whisper (MIT), ggml conversion by whisper.cpp;
U-2-Net (Apache-2.0), ONNX model hosted by rembg (MIT).
(ggerganov). The model file is downloaded by the user through the
model manager; it is never committed to this repo.

## Download / cache (manager core landed, Whisper base pinned)

- Model manager core is implemented and tested on both sides
  (`lib/core/model_manager.dart`, `rust_core/src/models.rs`): state machine
  `notInstalled → downloading → verifying → installed / failed`, progress
  and failure reporting, delete, cache layout `models/<id>/<file>`.
- SHA-256 verification uses pure-Dart and pure-Rust implementations
  (no new dependencies), pinned by NIST known-answer tests. Bytes that
  fail verification are discarded, never cached.
- Native boundaries exist: HTTPS downloader + on-disk storage with atomic
  `.part` writes (`lib/core/model_manager_io.dart`).
- **Whisper Burmese base/small q5, Whisper base, Whisper small, u2netp and all four Nara Mini voices are installable** (pinned above); every other entry
  still needs its real download URL, SHA-256 and exact size pinned
  from a verified source first. Until then those panels show the
  reason and keep install disabled.
- Auto-caption pipeline groundwork is in (`lib/core/auto_caption.dart`,
  `rust_core/src/auto_caption.rs`): FFmpeg 16 kHz mono WAV extraction
  plan, whisper.cpp runner abstraction, JSON → cue parsing, language
  picker, Generate gated on model installed + runner available. The
  unified sidecar locator (`docs/sidecars.md`) enables the real
  whisper-cli runner automatically when the binary is present
  (bundled `sidecars/`, `MM_CUT_WHISPER_CLI`, `MM_CUT_SIDECAR_DIR`
  or PATH); CI builds pinned whisper.cpp v1.9.6 for
  Windows/Linux/macOS on release tags. Without the binary the panel
  names the env var and stays honestly disabled.
- Background-removal pipeline groundwork is in
  (`lib/core/background_remove.dart`,
  `rust_core/src/background_remove.rs`): FFmpeg frame-extraction plan,
  ONNX matting runner abstraction, alpha-composite plan
  (transparent ProRes 4444 / blurred / solid color), background-style
  picker, Remove gated on model installed + runner available. The
  `mm-cut-matting` runner crate skeleton is in
  `tools/mm-cut-onnx-runner/` (inference behind the opt-in `ort`
  feature, not yet verified end-to-end), so in-app removal stays
  honestly disabled until that verification + bundling lands.
- AI-voice pipeline groundwork is in (`lib/core/ai_voice.dart`,
  `rust_core/src/ai_voice.rs`): conservative Burmese text
  normalization (punctuation mapping, long digit-run spelling; short
  numbers left for the Nara frontend's own Burmese number reading),
  sentence splitting, TTS runner abstraction, voice-WAV → timeline
  clip with probed (never guessed) duration, text + voice picker UI
  gated on model installed + runner available. No cloud TTS endpoint
  is used. The `mm-cut-tts` runner shares the same skeleton crate
  and status, inference is wired behind the `ort` feature (package read,
  encoder/decoder, WAV out) and raw Burmese text synthesizes through
  the ported Nara frontend (`tools/mm-cut-onnx-runner/src/g2p.rs`:
  syllable G2P, 85-entry exceptions lexicon, 1,219 mined voicing/schwa
  rules, number verbalization, names, char mapping, speech splitting;
  verified against upstream Python outputs). English words use a small
  built-in lexicon + letter spelling because upstream's Misaki/eSpeak
  dependency cannot ship in the sidecar. A synthesis smoke + bundling
  are still pending.
- Still planned: resumable downloads, storage-usage display, wiring the
  app-support directory per platform. Models live outside project files;
  deleting a model never deletes a project.
