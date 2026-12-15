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
pub mod api;
pub mod caption;
pub mod export;
pub mod models;
pub mod timeline;
