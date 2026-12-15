//! AI background-removal groundwork: on-device ONNX matting, no API.
//!
//! Pipeline (all local): FFmpeg extracts frames -> a local ONNX
//! matting runner (u2netp, pinned in the catalog) produces per-frame
//! alpha mattes -> FFmpeg composites over transparent / blurred /
//! solid-color backgrounds. This module owns the pure plan builders
//! so Dart and Rust behave identically; process execution stays a
//! platform concern. Nothing here fabricates a matte.

use crate::timeline::Clip;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BackgroundStyle {
    Transparent,
    Blur,
    Color,
}

fn num(v: f64) -> String {
    if !v.is_finite() || v < 0.0 {
        return "0".to_string();
    }
    if v == v.round() {
        format!("{}", v as i64)
    } else {
        format!("{v}")
    }
}

fn is_demo(clip: &Clip) -> bool {
    clip.source_path.starts_with("demo://")
}

/// FFmpeg argument list extracting the clip's trimmed window as PNG
/// frames at `fps` for the matting runner.
pub fn frame_extraction_plan(
    clip: &Clip,
    output_pattern: &str,
    fps: u32,
) -> Result<Vec<String>, String> {
    if is_demo(clip) {
        return Err("demo clips have no real frames to extract".to_string());
    }
    if !(1..=60).contains(&fps) {
        return Err(format!("fps must be 1..60, got {fps}"));
    }
    if clip.duration() <= 0.0 {
        return Err("clip has no usable duration".to_string());
    }
    Ok(vec![
        "-y".into(),
        "-ss".into(),
        num(clip.trim_start),
        "-to".into(),
        num(clip.trim_end),
        "-i".into(),
        clip.source_path.clone(),
        "-vf".into(),
        format!("fps={fps}"),
        "-q:v".into(),
        "2".into(),
        output_pattern.into(),
    ])
}

/// Argument list for the ONNX matting sidecar.
pub fn matting_args(model_path: &str, input_dir: &str, output_dir: &str) -> Vec<String> {
    vec![
        "--model".into(),
        model_path.into(),
        "--input".into(),
        input_dir.into(),
        "--output".into(),
        output_dir.into(),
    ]
}

/// FFmpeg argument list compositing the clip with its alpha matte
/// sequence over the chosen background. Transparent uses ProRes 4444
/// with alpha; blur/color produce H.264.
#[allow(clippy::too_many_arguments)]
pub fn alpha_composite_plan(
    clip: &Clip,
    matte_pattern: &str,
    style: BackgroundStyle,
    output_path: &str,
    width: u32,
    height: u32,
    fps: u32,
    color_hex: &str,
    blur_sigma: u32,
) -> Result<Vec<String>, String> {
    if is_demo(clip) {
        return Err("demo clips have no real video to composite".to_string());
    }
    if width == 0 || height == 0 || width % 2 == 1 || height % 2 == 1 {
        return Err("width/height must be positive and even".to_string());
    }
    if color_hex.len() != 6 || !color_hex.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err(format!("color_hex must be 6 hex digits, got {color_hex}"));
    }
    let mut args: Vec<String> = vec![
        "-y".into(),
        "-ss".into(),
        num(clip.trim_start),
        "-to".into(),
        num(clip.trim_end),
        "-i".into(),
        clip.source_path.clone(),
        "-framerate".into(),
        fps.to_string(),
        "-i".into(),
        matte_pattern.into(),
    ];
    let scale = format!(
        "scale={width}:{height}:force_original_aspect_ratio=decrease,\
         pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,setsar=1,fps={fps}"
    );
    let matte = format!("[1:v]scale={width}:{height},format=gray[matte]");
    let (filter, codec): (String, Vec<&str>) = match style {
        BackgroundStyle::Transparent => (
            format!(
                "[0:v]{scale}[fg0];{matte};\
                 [fg0][matte]alphamerge,format=yuva444p10le[vout]"
            ),
            vec!["-c:v", "prores_ks", "-profile:v", "4444"],
        ),
        BackgroundStyle::Blur => (
            format!(
                "[0:v]{scale},split[bg0][fg0];\
                 [bg0]gblur=sigma={blur_sigma}[bg];{matte};\
                 [fg0][matte]alphamerge[fg];\
                 [bg][fg]overlay=0:0:shortest=1,format=yuv420p[vout]"
            ),
            vec!["-c:v", "libx264"],
        ),
        BackgroundStyle::Color => (
            format!(
                "color=c=0x{color_hex}:s={width}x{height}:r={fps}[bg];\
                 [0:v]{scale}[fg0];{matte};\
                 [fg0][matte]alphamerge[fg];\
                 [bg][fg]overlay=0:0:shortest=1,format=yuv420p[vout]"
            ),
            vec!["-c:v", "libx264"],
        ),
    };
    args.extend([
        "-filter_complex".into(),
        filter,
        "-map".into(),
        "[vout]".into(),
    ]);
    args.extend(codec.iter().map(|s| s.to_string()));
    args.push(output_path.into());
    Ok(args)
}

/// Why a background-removal run cannot start, or `None` when it can.
/// Mirrors the Dart `backgroundRemoveBlocker`.
pub fn background_remove_blocker(
    clips: &[Clip],
    model_installed: bool,
    runner_available: bool,
    runner_status: &str,
) -> Option<String> {
    if clips.is_empty() {
        return Some("Add a clip to the timeline first.".to_string());
    }
    if clips.iter().any(is_demo) {
        return Some("Demo clips have no real video. Import a real video first.".to_string());
    }
    if !model_installed {
        return Some(
            "Install the u2netp matting model first (one-time 5 MB \
             download, then fully offline)."
                .to_string(),
        );
    }
    if !runner_available {
        return Some(runner_status.to_string());
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn clip() -> Clip {
        let mut c = Clip::new("c1", "clip", "/videos/a.mp4", 10.0);
        c.trim_start = 1.0;
        c.trim_end = 4.0;
        c
    }

    #[test]
    fn frame_plan_uses_trim_window_and_fps() {
        let plan = frame_extraction_plan(&clip(), "frames/frame_%06d.png", 30).unwrap();
        let joined = plan.join(" ");
        assert!(joined.contains("-ss 1 -to 4 -i /videos/a.mp4"));
        assert!(joined.contains("fps=30"));
        assert_eq!(plan.last().unwrap(), "frames/frame_%06d.png");
        assert!(frame_extraction_plan(&clip(), "x", 0).is_err());
        let demo = Clip::new("d", "demo", "demo://a", 5.0);
        assert!(frame_extraction_plan(&demo, "x", 30).is_err());
    }

    #[test]
    fn composite_plans_per_style() {
        let c = clip();
        let t = alpha_composite_plan(
            &c,
            "mattes/frame_%06d.png",
            BackgroundStyle::Transparent,
            "out.mov",
            1080,
            1920,
            30,
            "00B140",
            20,
        )
        .unwrap()
        .join(" ");
        assert!(t.contains("alphamerge,format=yuva444p10le"));
        assert!(t.contains("prores_ks"));
        let b = alpha_composite_plan(
            &c,
            "m/%06d.png",
            BackgroundStyle::Blur,
            "out.mp4",
            720,
            1280,
            30,
            "00B140",
            20,
        )
        .unwrap()
        .join(" ");
        assert!(b.contains("gblur=sigma=20"));
        assert!(b.contains("overlay=0:0"));
        let col = alpha_composite_plan(
            &c,
            "m/%06d.png",
            BackgroundStyle::Color,
            "out.mp4",
            720,
            1280,
            30,
            "FF0000",
            20,
        )
        .unwrap()
        .join(" ");
        assert!(col.contains("color=c=0xFF0000:s=720x1280:r=30"));
        // Odd dimensions and bad hex are refused, never guessed.
        assert!(alpha_composite_plan(
            &c,
            "m",
            BackgroundStyle::Color,
            "o",
            721,
            1280,
            30,
            "FF0000",
            20
        )
        .is_err());
        assert!(alpha_composite_plan(
            &c,
            "m",
            BackgroundStyle::Color,
            "o",
            720,
            1280,
            30,
            "red",
            20
        )
        .is_err());
    }

    #[test]
    fn blocker_gating_order() {
        let real = vec![clip()];
        assert!(background_remove_blocker(&[], false, false, "no runner").is_some());
        let demo = vec![Clip::new("d", "demo", "demo://a", 5.0)];
        assert!(background_remove_blocker(&demo, true, true, "")
            .unwrap()
            .contains("Demo"));
        assert!(background_remove_blocker(&real, false, true, "")
            .unwrap()
            .contains("u2netp"));
        assert_eq!(
            background_remove_blocker(&real, true, false, "no runner").unwrap(),
            "no runner"
        );
        assert!(background_remove_blocker(&real, true, true, "").is_none());
    }

    #[test]
    fn matting_args_shape() {
        assert_eq!(
            matting_args("m.onnx", "in", "out"),
            vec!["--model", "m.onnx", "--input", "in", "--output", "out"]
        );
    }
}
