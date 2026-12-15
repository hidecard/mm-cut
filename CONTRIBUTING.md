# Contributing to Mm Cut

Thanks for helping make a free, no-API video editor.

## Ground rules

- **No API, ever.** AI features run on-device with open models. Do not add
  cloud inference, API keys, accounts, or per-use fees.
- **Never fake an AI result.** If a model is not installed, the UI says so.
- **No watermark, no paywall.** Export stays free.
- **Licenses matter.** Check every model/library license before bundling;
  record it in `docs/ai-models.md`. Non-commercial models (e.g. CC BY-NC)
  must be flagged and never shipped as the default in a public build.
- **Offline-friendly.** Prefer zero-dependency code; justify any new
  pub.dev/crates.io dependency.

## Workflow

1. Fork, branch from `main`.
2. Keep Dart core logic (`lib/core/`) and the Rust core (`rust_core/`) in
   sync — same behavior, tests on both sides.
3. Verify before opening a PR:
   ```bash
   flutter analyze && flutter test
   cd rust_core && cargo test
   ```
4. UI changes: check phone + desktop widths, light + dark.
5. Update `CHANGELOG.md` under an "Unreleased" heading.

## Where things live

- `lib/ui/` — Flutter editor UI
- `lib/core/` — Dart core interfaces + local implementation
- `rust_core/` — Rust engine (`mm_cut_core`)
- `docs/` — architecture, roadmap, AI models, building
