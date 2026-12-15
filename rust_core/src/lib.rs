//! Mm Cut core engine.
//!
//! Pure-std Rust: timeline/project model, caption cues + SRT, FFmpeg
//! export-plan generation (as data), and on-device AI job descriptors.
//! No network, no API keys, no per-use fees — AI models run on the
//! user's device (stage 2).
//!
//! The Dart UI mirrors this logic in `lib/core/` until the
//! flutter_rust_bridge wiring lands; `api` is the surface that bridge
//! will expose.

pub mod ai;
pub mod ai_voice;
pub mod api;
pub mod auto_caption;
pub mod background_remove;
pub mod caption;
pub mod export;
pub mod models;
pub mod sha256;
pub mod sidecar;
pub mod timeline;

mod frb_generated; /* AUTO INJECTED BY flutter_rust_bridge. This line may not be accurate, and you can change it according to your needs. */
