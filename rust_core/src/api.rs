//! Surface intended for flutter_rust_bridge (stage 2).
//!
//! These plain functions are what the bridge will expose to Dart. They are
//! deliberately simple (owned values, no lifetimes) so code generation is
//! straightforward. Until the bridge is wired, the Dart UI uses a local
//! implementation of the same logic (`lib/core/core_service.dart`) — the
//! bridge is NOT connected yet, and the README says so.

use crate::ai::{ai_jobs, AiJobDescriptor};
use crate::caption::{captions_to_srt, CaptionCue};
use crate::export::{export_plan, ExportSettings};
use crate::timeline::{clamp_trim, Clip, Project};

pub fn core_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

pub fn total_duration(clips: Vec<Clip>) -> f64 {
    Project {
        name: String::new(),
        clips,
    }
    .total_duration()
}

pub fn split_at(clips: Vec<Clip>, t: f64) -> Vec<Clip> {
    let mut project = Project {
        name: String::new(),
        clips,
    };
    project.split_at(t);
    project.clips
}

pub fn trim_window(clip: Clip, start: f64, end: f64) -> (f64, f64) {
    clamp_trim(&clip, start, end)
}

pub fn make_srt(cues: Vec<CaptionCue>) -> String {
    captions_to_srt(&cues)
}

pub fn make_export_plan(
    clips: Vec<Clip>,
    settings: ExportSettings,
    output_path: String,
) -> Vec<String> {
    export_plan(&clips, &settings, &output_path)
}

pub fn list_ai_jobs() -> Vec<AiJobDescriptor> {
    ai_jobs()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn api_surface_works() {
        assert_eq!(core_version(), "0.1.0");
        let clips = vec![Clip::new("a", "A", "demo://a", 10.0)];
        assert_eq!(total_duration(clips.clone()), 10.0);
        assert_eq!(split_at(clips, 4.0).len(), 2);
        assert_eq!(list_ai_jobs().len(), 3);
    }
}
