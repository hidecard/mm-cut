//! Export-plan generation: an FFmpeg argument list as data.
//! Stage 2 executes this with a bundled FFmpeg; nothing runs here.

use crate::timeline::Clip;

#[derive(Debug, Clone, PartialEq)]
pub struct ExportSettings {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub video_bitrate_kbps: u32,
}

impl Default for ExportSettings {
    fn default() -> Self {
        Self {
            width: 1080,
            height: 1920,
            fps: 30,
            video_bitrate_kbps: 8000,
        }
    }
}

impl ExportSettings {
    /// Mm Cut never adds a watermark — that is the point of the project.
    pub fn watermark(&self) -> bool {
        false
    }
}

/// Build the FFmpeg argument list. Returns an empty vec for no clips or an
/// empty output path (the Dart mirror throws ArgumentError instead).
/// Multi-clip plans normalize every input before concat and keep all
/// filtering inside filter_complex (FFmpeg refuses -vf together with
/// -filter_complex on the same stream). Assumes each clip has an audio
/// stream; stage-2 probing will insert silence for silent clips.
pub fn export_plan(clips: &[Clip], settings: &ExportSettings, output_path: &str) -> Vec<String> {
    if clips.is_empty() || output_path.trim().is_empty() {
        return Vec::new();
    }
    // libx264 + yuv420p requires even dimensions; clamp fps/bitrate sane.
    let even = |v: u32| {
        if v < 2 {
            2
        } else if v % 2 == 1 {
            v - 1
        } else {
            v
        }
    };
    let width = even(settings.width);
    let height = even(settings.height);
    let fps = settings.fps.clamp(1, 120);
    let bitrate = settings.video_bitrate_kbps.max(100);
    let scale_chain = format!(
        "scale={width}:{height}:force_original_aspect_ratio=decrease:force_divisible_by=2,         pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,setsar=1,fps={fps},format=yuv420p,         setpts=PTS-STARTPTS"
    );

    let mut args: Vec<String> = vec!["ffmpeg".into(), "-y".into()];
    for clip in clips {
        let start = if clip.trim_start.is_finite() && clip.trim_start > 0.0 {
            clip.trim_start
        } else {
            0.0
        };
        let end = if clip.trim_end.is_finite() && clip.trim_end > start {
            clip.trim_end
        } else {
            start + 0.1
        };
        args.extend([
            "-ss".into(),
            format!("{start:.3}"),
            "-to".into(),
            format!("{end:.3}"),
            "-i".into(),
            clip.source_path.clone(),
        ]);
    }
    if clips.len() > 1 {
        let mut chains: Vec<String> = Vec::new();
        for i in 0..clips.len() {
            chains.push(format!("[{i}:v]{scale_chain}[v{i}]"));
            chains.push(format!(
                "[{i}:a]aresample=48000:async=1:first_pts=0,                 aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,                 asetpts=PTS-STARTPTS[a{i}]"
            ));
        }
        let inputs: String = (0..clips.len()).map(|i| format!("[v{i}][a{i}]")).collect();
        chains.push(format!("{inputs}concat=n={}:v=1:a=1[v][a]", clips.len()));
        args.extend([
            "-filter_complex".into(),
            chains.join(";"),
            "-map".into(),
            "[v]".into(),
            "-map".into(),
            "[a]".into(),
        ]);
    } else {
        args.extend([
            "-vf".into(),
            scale_chain,
            "-map".into(),
            "0:v:0".into(),
            "-map".into(),
            "0:a?".into(),
        ]);
    }
    args.extend([
        "-c:v".into(),
        "libx264".into(),
        "-b:v".into(),
        format!("{bitrate}k"),
        "-c:a".into(),
        "aac".into(),
        "-b:a".into(),
        "192k".into(),
        "-movflags".into(),
        "+faststart".into(),
        output_path.into(),
    ]);
    args
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plan_concats_and_scales() {
        let clips = vec![
            Clip::new("a", "A", "demo://a", 10.0),
            Clip::new("b", "B", "demo://b", 20.0),
        ];
        let plan = export_plan(&clips, &ExportSettings::default(), "out.mp4");
        assert_eq!(plan[0], "ffmpeg");
        let joined = plan.join(" ");
        assert!(joined.contains("concat=n=2:v=1:a=1"));
        assert!(joined.contains("scale=1080:1920"));
        assert_eq!(plan.last().unwrap(), "out.mp4");
        assert!(!ExportSettings::default().watermark());
    }

    #[test]
    fn multi_clip_plan_has_no_vf_and_normalizes_before_concat() {
        let clips = vec![
            Clip::new("a", "A", "demo://a", 10.0),
            Clip::new("b", "B", "demo://b", 20.0),
        ];
        let plan = export_plan(&clips, &ExportSettings::default(), "out.mp4");
        assert!(!plan.iter().any(|a| a == "-vf"), "{plan:?}");
        let graph = &plan[plan.iter().position(|a| a == "-filter_complex").unwrap() + 1];
        assert!(graph.contains("[0:v]scale=1080:1920"), "{graph}");
        assert!(graph.contains("[v0][a0][v1][a1]concat=n=2"), "{graph}");
    }

    #[test]
    fn odd_dimensions_are_forced_even_and_empty_is_empty() {
        let clips = vec![Clip::new("a", "A", "/tmp/a.mp4", 10.0)];
        let settings = ExportSettings {
            width: 405,
            height: 721,
            fps: 0,
            video_bitrate_kbps: 1,
        };
        let joined = export_plan(&clips, &settings, "out.mp4").join(" ");
        assert!(joined.contains("scale=404:720"), "{joined}");
        assert!(joined.contains("fps=1"), "{joined}");
        assert!(export_plan(&[], &ExportSettings::default(), "out.mp4").is_empty());
        assert!(export_plan(&clips, &ExportSettings::default(), " ").is_empty());
    }

    #[test]
    fn single_clip_has_no_concat() {
        let clips = vec![Clip::new("a", "A", "/tmp/a.mp4", 10.0)];
        let plan = export_plan(&clips, &ExportSettings::default(), "out.mp4");
        assert!(!plan.join(" ").contains("concat"));
    }
}
