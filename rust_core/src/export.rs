//! Export-plan generation: an FFmpeg argument list as data.
//! Stage 2 executes this with a bundled FFmpeg; nothing runs here.

use crate::timeline::{clean_fade, clean_rotation, clean_volume, Clip};

#[derive(Debug, Clone, PartialEq)]
pub struct ExportSettings {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub video_bitrate_kbps: u32,
    /// "pad" (letterbox) or "crop" (fill frame).
    pub fit_mode: String,
    /// SRT path to burn captions in from (empty = no burn-in). The
    /// caller writes the SRT file; the plan only references it.
    pub burn_in_srt_path: String,
    /// Background music path (empty = none), looped + amix in export.
    pub background_track_path: String,
    pub background_track_volume: f64,
}

impl Default for ExportSettings {
    fn default() -> Self {
        Self {
            width: 1080,
            height: 1920,
            fps: 30,
            video_bitrate_kbps: 8000,
            fit_mode: "pad".to_string(),
            burn_in_srt_path: String::new(),
            background_track_path: String::new(),
            background_track_volume: 0.5,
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
/// -filter_complex on the same stream). Silent clips (`has_audio`
/// false) contribute generated silence (`anullsrc`); a non-empty
/// `burn_in_srt_path` burns captions in via the `subtitles` filter.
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
    let filter_chain = |name: &str| -> &'static str {
        match name {
            "vivid" => "eq=brightness=0.02:contrast=1.12:saturation=1.35,",
            "warm" => {
                "eq=brightness=0.03:contrast=1.05:saturation=1.15,\
                 colorbalance=rs=0.12:gs=0.02:bs=-0.12,"
            }
            "cool" => {
                "eq=contrast=1.05:saturation=1.08,\
                 colorbalance=rs=-0.10:gs=0.0:bs=0.14,"
            }
            "mono" => "hue=s=0,eq=contrast=1.10:brightness=0.01,",
            _ => "",
        }
    };
    let escape_drawtext = |text: &str| -> String {
        let collapsed: String = text.split_whitespace().collect::<Vec<_>>().join(" ");
        collapsed
            .replace('\\', "\\\\")
            .replace(':', "\\:")
            .replace('\'', "\\'")
            .replace('%', "\\%")
            .replace('[', "\\[")
            .replace(']', "\\]")
            .replace(';', "\\;")
            .replace(',', "\\,")
    };
    // Per-clip video chain: fit/crop, speed, filter, fades, text overlay.
    let video_chain = |clip: &Clip| -> String {
        let fit = if settings.fit_mode == "crop" {
            format!(
                "scale={width}:{height}:force_original_aspect_ratio=increase:\
                 force_divisible_by=2,crop={width}:{height},"
            )
        } else {
            format!(
                "scale={width}:{height}:force_original_aspect_ratio=decrease:\
                 force_divisible_by=2,pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,"
            )
        };
        let dur = clip.duration();
        let fade_in = clean_fade(clip.fade_in).clamp(0.0, dur / 2.0);
        let fade_out = clean_fade(clip.fade_out).clamp(0.0, dur / 2.0);
        let mut orient = String::new();
        match clean_rotation(clip.rotation_deg) {
            90 => orient.push_str("transpose=1,"),
            180 => orient.push_str("hflip,vflip,"),
            270 => orient.push_str("transpose=2,"),
            _ => {}
        }
        if clip.flip_h {
            orient.push_str("hflip,");
        }
        if clip.flip_v {
            orient.push_str("vflip,");
        }
        if clip.reversed && !clip.is_image() {
            orient.push_str("reverse,");
        }
        let mut chain = format!(
            "{orient}{fit}setsar=1,setpts=(PTS-STARTPTS)/{:.3},fps={fps},{}",
            clip.effective_speed(),
            filter_chain(&clip.filter)
        );
        if fade_in > 0.0 {
            chain.push_str(&format!("fade=t=in:st=0:d={fade_in:.3},"));
        }
        if fade_out > 0.0 && dur > fade_out {
            chain.push_str(&format!(
                "fade=t=out:st={:.3}:d={fade_out:.3},",
                dur - fade_out
            ));
        }
        let text = escape_drawtext(&clip.text_overlay);
        if !text.is_empty() {
            chain.push_str(&format!(
                "drawtext=text='{text}':fontsize=h/18:fontcolor=white:\
                 borderw=2:bordercolor=black@0.7:box=1:boxcolor=black@0.35:\
                 boxborderw=12:x=(w-text_w)/2:y=h-text_h-h/12,"
            ));
        }
        chain.push_str("format=yuv420p");
        chain
    };
    // Per-clip audio chain: resample, tempo (chained), gain, fades.
    let audio_chain = |clip: &Clip| -> String {
        let dur = clip.duration();
        let fade_in = clean_fade(clip.fade_in).clamp(0.0, dur / 2.0);
        let fade_out = clean_fade(clip.fade_out).clamp(0.0, dur / 2.0);
        let mut remaining = clip.effective_speed();
        let mut chain = String::from(if clip.reversed { "areverse," } else { "" });
        chain.push_str(
            "aresample=48000:async=1:first_pts=0,\
             aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,\
             asetpts=PTS-STARTPTS",
        );
        while remaining < 0.5 {
            chain.push_str(",atempo=0.500");
            remaining /= 0.5;
        }
        while remaining > 2.0 {
            chain.push_str(",atempo=2.000");
            remaining /= 2.0;
        }
        if (remaining - 1.0).abs() > 0.001 {
            chain.push_str(&format!(",atempo={remaining:.3}"));
        }
        if (clip.effective_volume() - 1.0).abs() > 0.001 {
            chain.push_str(&format!(",volume={:.3}", clip.effective_volume()));
        }
        if fade_in > 0.0 {
            chain.push_str(&format!(",afade=t=in:st=0:d={fade_in:.3}"));
        }
        if fade_out > 0.0 && dur > fade_out {
            chain.push_str(&format!(
                ",afade=t=out:st={:.3}:d={fade_out:.3}",
                dur - fade_out
            ));
        }
        chain
    };

    // Silent clip: generated silence trimmed to timeline duration.
    let silence_chain = |clip: &Clip| -> String {
        format!(
            "anullsrc=channel_layout=stereo:sample_rate=48000,             atrim=0:{:.3},asetpts=PTS-STARTPTS,             aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo",
            clip.duration()
        )
    };
    let burn_in = !settings.burn_in_srt_path.trim().is_empty();
    let subtitles_filter = || -> String {
        let escaped = settings
            .burn_in_srt_path
            .trim()
            .replace('\\', "/")
            .replace(':', "\\:")
            .replace('\'', "\\'")
            .replace(',', "\\,")
            .replace(';', "\\;")
            .replace('[', "\\[")
            .replace(']', "\\]");
        format!(
            "subtitles=filename='{escaped}':force_style='FontSize=18,             PrimaryColour=&HFFFFFF,OutlineColour=&H80000000,BorderStyle=1,             Outline=2,MarginV=24'"
        )
    };

    let has_music = !settings.background_track_path.trim().is_empty();
    let total_duration: f64 = clips.iter().map(|c| c.duration()).sum();
    let mut args: Vec<String> = vec!["ffmpeg".into(), "-y".into()];
    for clip in clips {
        if clip.is_image() {
            args.extend([
                "-loop".into(),
                "1".into(),
                "-framerate".into(),
                format!("{fps}"),
                "-t".into(),
                format!("{:.3}", clip.duration()),
                "-i".into(),
                clip.source_path.clone(),
            ]);
            continue;
        }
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
    if has_music {
        args.extend([
            "-stream_loop".into(),
            "-1".into(),
            "-i".into(),
            settings.background_track_path.clone(),
        ]);
    }
    let use_complex = clips.len() > 1
        || burn_in
        || has_music
        || clips.iter().any(|c| !c.has_audio || c.is_image());
    if use_complex {
        let mut chains: Vec<String> = Vec::new();
        for (i, clip) in clips.iter().enumerate() {
            chains.push(format!("[{i}:v]{}[v{i}]", video_chain(clip)));
            if clip.has_audio {
                chains.push(format!("[{i}:a]{}[a{i}]", audio_chain(clip)));
            } else {
                chains.push(format!("{}[a{i}]", silence_chain(clip)));
            }
        }
        let mut video_label = "v0".to_string();
        let mut audio_label = "a0".to_string();
        if clips.len() > 1 {
            let inputs: String = (0..clips.len()).map(|i| format!("[v{i}][a{i}]")).collect();
            chains.push(format!("{inputs}concat=n={}:v=1:a=1[v][a]", clips.len()));
            video_label = "v".to_string();
            audio_label = "a".to_string();
        }
        if burn_in {
            chains.push(format!("[{video_label}]{}[vout]", subtitles_filter()));
            video_label = "vout".to_string();
        }
        if has_music {
            let music_index = clips.len();
            chains.push(format!(
                "[{music_index}:a]aresample=48000:async=1:first_pts=0,\
                 aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,\
                 volume={:.3},atrim=0:{total_duration:.3},asetpts=PTS-STARTPTS[bgm]",
                clean_volume(settings.background_track_volume)
            ));
            chains.push(format!(
                "[{audio_label}][bgm]amix=inputs=2:duration=first:\
                 dropout_transition=0:normalize=0[aout]"
            ));
            audio_label = "aout".to_string();
        }
        args.extend([
            "-filter_complex".into(),
            chains.join(";"),
            "-map".into(),
            format!("[{video_label}]"),
            "-map".into(),
            format!("[{audio_label}]"),
        ]);
    } else {
        args.extend([
            "-vf".into(),
            video_chain(&clips[0]),
            "-af".into(),
            audio_chain(&clips[0]),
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
            fit_mode: "pad".into(),
            burn_in_srt_path: String::new(),
            background_track_path: String::new(),
            background_track_volume: 0.5,
        };
        let joined = export_plan(&clips, &settings, "out.mp4").join(" ");
        assert!(joined.contains("scale=404:720"), "{joined}");
        assert!(joined.contains("fps=1"), "{joined}");
        assert!(export_plan(&[], &ExportSettings::default(), "out.mp4").is_empty());
        assert!(export_plan(&clips, &ExportSettings::default(), " ").is_empty());
    }

    #[test]
    fn effects_plan_speed_volume_filter_fades_text_crop() {
        let mut c = Clip::new("a", "A", "/tmp/a.mp4", 10.0);
        c.speed = 0.25;
        c.volume = 0.0;
        c.filter = "mono".into();
        c.fade_in = 1.0;
        c.fade_out = 2.0;
        c.text_overlay = "Hi: 100%".into();
        let settings = ExportSettings {
            fit_mode: "crop".into(),
            ..Default::default()
        };
        let joined = export_plan(&[c], &settings, "out.mp4").join(" ");
        assert!(joined.contains("crop=1080:1920"), "{joined}");
        assert!(joined.contains("setpts=(PTS-STARTPTS)/0.250"), "{joined}");
        assert!(joined.contains("atempo=0.500,atempo=0.500"), "{joined}");
        assert!(joined.contains("volume=0.000"), "{joined}");
        assert!(joined.contains("hue=s=0"), "{joined}");
        assert!(joined.contains("fade=t=out:st=38.000:d=2.000"), "{joined}");
        assert!(joined.contains(r"drawtext=text='Hi\: 100\%'"), "{joined}");
    }

    #[test]
    fn single_clip_has_no_concat() {
        let clips = vec![Clip::new("a", "A", "/tmp/a.mp4", 10.0)];
        let plan = export_plan(&clips, &ExportSettings::default(), "out.mp4");
        assert!(!plan.join(" ").contains("concat"));
    }

    #[test]
    fn silent_clip_gets_anullsrc_silence() {
        let mut silent = Clip::new("s", "S", "/tmp/s.mp4", 4.0);
        silent.has_audio = false;
        let clips = vec![Clip::new("a", "A", "/tmp/a.mp4", 4.0), silent];
        let joined = export_plan(&clips, &ExportSettings::default(), "out.mp4").join(" ");
        assert!(
            joined.contains("anullsrc=channel_layout=stereo"),
            "{joined}"
        );
        assert!(joined.contains("atrim=0:4.000"), "{joined}");
        assert!(!joined.contains("[1:a]"), "{joined}");
        assert!(joined.contains("concat=n=2:v=1:a=1"), "{joined}");
    }

    #[test]
    fn photo_music_orient_reverse_plan() {
        let mut photo = Clip::new("p", "Photo", "/tmp/p.png", 0.0);
        photo.kind = "image".into();
        photo.image_duration = 3.0;
        photo.has_audio = false;
        photo.rotation_deg = 90;
        let mut vid = Clip::new("v", "V", "/tmp/v.mp4", 4.0);
        vid.flip_h = true;
        vid.reversed = true;
        let settings = ExportSettings {
            background_track_path: "/tmp/music.mp3".into(),
            background_track_volume: 0.5,
            ..Default::default()
        };
        let plan = export_plan(&[photo, vid], &settings, "out.mp4");
        let joined = plan.join(" ");
        assert!(
            joined.contains("-loop 1 -framerate 30 -t 3.000 -i /tmp/p.png"),
            "{joined}"
        );
        assert!(
            joined.contains("-stream_loop -1 -i /tmp/music.mp3"),
            "{joined}"
        );
        assert!(joined.contains("transpose=1,"), "{joined}");
        assert!(joined.contains("hflip,reverse,"), "{joined}");
        assert!(joined.contains("areverse,"), "{joined}");
        assert!(joined.contains("amix=inputs=2"), "{joined}");
        assert!(joined.contains("[aout]"), "{joined}");
    }

    #[test]
    fn burn_in_subtitles_filter_after_concat() {
        let clips = vec![
            Clip::new("a", "A", "/tmp/a.mp4", 4.0),
            Clip::new("b", "B", "/tmp/b.mp4", 4.0),
        ];
        let settings = ExportSettings {
            burn_in_srt_path: r"C:\tmp\caps.srt".into(),
            ..Default::default()
        };
        let joined = export_plan(&clips, &settings, "out.mp4").join(" ");
        assert!(
            joined.contains(r"subtitles=filename='C\:/tmp/caps.srt'"),
            "{joined}"
        );
        assert!(joined.contains("[vout]"), "{joined}");
    }
}
