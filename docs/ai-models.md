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
| Auto captions | Whisper base (multilingual) | ~80 MB | MIT | Fast; Burmese + English |
| Auto captions | Whisper small | ~250 MB | MIT | Better Burmese accuracy, slower on phones |
| Background remove | MediaPipe selfie segmenter | ~1 MB | Apache-2.0 | Real-time preview |
| Background remove | MODNet portrait matting | ~13 MB | Apache-2.0 | Soft edges/hair for export |
| AI voice (Burmese) | Apache-licensed Burmese TTS via sherpa-onnx | ~60 MB | Apache-2.0 (target) | Required for public builds |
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

- Burmese is a lower-resource language for Whisper: expect caption errors,
  especially with the base model. Captions are always editable, and the
  small model is offered for better accuracy.
- Background removal edges (hair, fingers, held objects) will not match a
  green screen; preview uses the fast segmenter, export the quality matter.
- Offline Burmese TTS will sound less natural than cloud neural voices.
  That is the trade for free + offline + no API, and the UI says so.

## Download / cache (manager core landed, sources not yet pinned)

- Model manager core is implemented and tested on both sides
  (`lib/core/model_manager.dart`, `rust_core/src/models.rs`): state machine
  `notInstalled → downloading → verifying → installed / failed`, progress
  and failure reporting, delete, cache layout `models/<id>/<file>`.
- SHA-256 verification uses pure-Dart and pure-Rust implementations
  (no new dependencies), pinned by NIST known-answer tests. Bytes that
  fail verification are discarded, never cached.
- Native boundaries exist: HTTPS downloader + on-disk storage with atomic
  `.part` writes (`lib/core/model_manager_io.dart`).
- **No catalog entry is installable yet**: each model's real download URL,
  SHA-256 and exact size must be pinned from a verified source first.
  Until then the AI panels show the reason and keep install disabled.
- Still planned: resumable downloads, storage-usage display, wiring the
  app-support directory per platform. Models live outside project files;
  deleting a model never deletes a project.
