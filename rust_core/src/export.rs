//! Export-plan generation: an FFmpeg argument list as data.
//! Stage 2 executes this with a bundled FFmpeg; nothing runs here.

use crate::timeline::{clean_fade, clean_rotation, clean_volume, xfade_name, Clip, Project};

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
    /// Caption style preset name:
    /// classic|largeYellow|topWhite|centerCyan.
    pub caption_style: String,
}

/// One extra audio track (music/voice) for multi-track export.
/// Mirrors Dart `AudioTrack`; the bridge schema still carries only
/// the single background track, so multi-track plans route Dart-side
/// until the schema grows — this helper keeps the chain format
/// identical on both sides.
#[derive(Debug, Clone, PartialEq)]
pub struct AudioTrack {
    pub source_path: String,
    pub volume: f64,
    pub start_offset: f64,
    pub loop_track: bool,
}

/// FFmpeg filter chain for one extra track: resample, gain, trim to
/// the remaining timeline, then `adelay` to its start offset.
pub fn audio_track_chain(
    input_index: usize,
    track: &AudioTrack,
    total_duration: f64,
    label: &str,
) -> String {
    let offset = if track.start_offset.is_finite() {
        track.start_offset.clamp(0.0, 3600.0)
    } else {
        0.0
    };
    let delay_ms = (offset * 1000.0).round() as i64;
    let delay = if delay_ms > 0 {
        format!(",adelay={delay_ms}|{delay_ms}")
    } else {
        String::new()
    };
    format!(
        "[{input_index}:a]aresample=48000:async=1:first_pts=0,\
         aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,\
         volume={:.3},atrim=0:{:.3},asetpts=PTS-STARTPTS{delay}[{label}]",
        clean_volume(track.volume),
        (total_duration - offset).max(0.0)
    )
}

/// One free keyframe (scale/position/opacity over clip time).
/// Mirrors Dart `Keyframe`; the bridge schema carries no
/// keyframes yet, so keyframed plans route Dart-side until the
/// schema grows — these helpers keep the chain format identical.
#[derive(Debug, Clone, PartialEq)]
pub struct Keyframe {
    pub time: f64,
    pub scale: f64,
    pub offset_x: f64,
    pub offset_y: f64,
    pub opacity: f64,
}

fn kf_num(v: f64) -> String {
    let mut s = format!("{v:.4}");
    if s.contains('.') {
        while s.ends_with('0') {
            s.pop();
        }
        if s.ends_with('.') {
            s.pop();
        }
    }
    if s.is_empty() || s == "-0" {
        "0".to_string()
    } else {
        s
    }
}

fn clean_kf(k: &Keyframe) -> Keyframe {
    Keyframe {
        time: if k.time.is_finite() && k.time > 0.0 {
            k.time
        } else {
            0.0
        },
        scale: if k.scale.is_finite() {
            k.scale.clamp(0.25, 3.0)
        } else {
            1.0
        },
        offset_x: if k.offset_x.is_finite() {
            k.offset_x.clamp(-1.0, 1.0)
        } else {
            0.0
        },
        offset_y: if k.offset_y.is_finite() {
            k.offset_y.clamp(-1.0, 1.0)
        } else {
            0.0
        },
        opacity: if k.opacity.is_finite() {
            k.opacity.clamp(0.0, 1.0)
        } else {
            1.0
        },
    }
}

fn sorted_keyframes(keyframes: &[Keyframe]) -> Vec<Keyframe> {
    let mut ks: Vec<Keyframe> = keyframes.iter().map(clean_kf).collect();
    ks.sort_by(|a, b| a.time.partial_cmp(&b.time).unwrap());
    let mut out: Vec<Keyframe> = Vec::new();
    for k in ks {
        if let Some(last) = out.last_mut() {
            if (k.time - last.time).abs() < 0.001 {
                *last = k;
                continue;
            }
        }
        out.push(k);
    }
    out
}

/// Piecewise-linear FFmpeg expression for one keyframed property
/// (mirror of Dart `keyframeExpr`); commas escaped for filtergraph.
pub fn keyframe_expr(keyframes: &[Keyframe], pick: fn(&Keyframe) -> f64, time_var: &str) -> String {
    let ks = sorted_keyframes(keyframes);
    if ks.is_empty() {
        return "0".to_string();
    }
    if ks.len() == 1 {
        return kf_num(pick(&ks[0]));
    }
    let mut expr = kf_num(pick(ks.last().unwrap()));
    for i in (0..ks.len() - 1).rev() {
        let (a, b) = (&ks[i], &ks[i + 1]);
        let span = b.time - a.time;
        let slope = if span <= 0.0 {
            0.0
        } else {
            (pick(b) - pick(a)) / span
        };
        let segment = format!(
            "{}+{}*({time_var}-{})",
            kf_num(pick(a)),
            kf_num(slope),
            kf_num(a.time)
        );
        expr = format!(
            "if(lt({time_var}\\,{})\\,{segment}\\,{expr})",
            kf_num(b.time)
        );
    }
    format!(
        "if(lt({time_var}\\,{})\\,{}\\,{expr})",
        kf_num(ks[0].time),
        kf_num(pick(&ks[0]))
    )
}

/// FFmpeg chain (trailing comma) rendering keyframes on a
/// width x height frame; empty when none/all identity. Mirror of
/// Dart `keyframeFilterChain`: oversized black pad, animated
/// scale(eval=frame) + crop; opacity via colorchannelmixer
/// (constant) or geq (varying, exact but slower).
pub fn keyframe_filter_chain(keyframes: &[Keyframe], width: u32, height: u32) -> String {
    let ks = sorted_keyframes(keyframes);
    if ks.is_empty()
        || ks
            .iter()
            .all(|k| k.scale == 1.0 && k.offset_x == 0.0 && k.offset_y == 0.0 && k.opacity == 1.0)
    {
        return String::new();
    }
    let mut buf = String::new();
    if ks
        .iter()
        .any(|k| k.scale != 1.0 || k.offset_x != 0.0 || k.offset_y != 0.0)
    {
        let min_scale = ks.iter().map(|k| k.scale).fold(f64::INFINITY, f64::min);
        let max_offset = ks
            .iter()
            .map(|k| k.offset_x.abs().max(k.offset_y.abs()))
            .fold(0.0, f64::max);
        let mut factor = ((1.0 + 2.0 * max_offset) / min_scale).ceil() as u32 + 1;
        factor = factor.clamp(3, 7);
        let scale = keyframe_expr(&ks, |k| k.scale, "t");
        let ox = keyframe_expr(&ks, |k| k.offset_x, "t");
        let oy = keyframe_expr(&ks, |k| k.offset_y, "t");
        buf.push_str(&format!(
            "pad={}:{}:(ow-iw)/2:(oh-ih)/2:black,\
             scale=w='trunc(iw*({scale})/2)*2':h='trunc(ih*({scale})/2)*2':eval=frame,\
             crop={width}:{height}:\
             x='min(max((in_w-{width})/2-({ox})*{width}\\,0)\\,in_w-{width})':\
             y='min(max((in_h-{height})/2-({oy})*{height}\\,0)\\,in_h-{height})',",
            width * factor,
            height * factor
        ));
    }
    let mut opacities: Vec<f64> = ks.iter().map(|k| k.opacity).collect();
    opacities.sort_by(|a, b| a.partial_cmp(b).unwrap());
    opacities.dedup();
    if opacities.iter().any(|o| *o < 1.0) {
        if opacities.len() == 1 {
            let c = kf_num(opacities[0]);
            buf.push_str(&format!("colorchannelmixer=rr={c}:gg={c}:bb={c},"));
        } else {
            let o = keyframe_expr(&ks, |k| k.opacity, "T");
            buf.push_str(&format!(
                "format=rgb24,geq=r='r(X\\,Y)*({o})':g='g(X\\,Y)*({o})':b='b(X\\,Y)*({o})',"
            ));
        }
    }
    buf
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
            caption_style: "classic".to_string(),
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
        let freeze = if clip.is_frozen() {
            format!(
                "trim=start_frame=0:end_frame=1,setpts=PTS-STARTPTS,loop=loop=-1:size=1:start=0,trim=duration={dur:.3},setpts=PTS-STARTPTS,"
            )
        } else {
            String::new()
        };
        let speed = if clip.is_frozen() {
            1.0
        } else {
            clip.effective_speed()
        };
        let mut chain =
            format!("{orient}{freeze}{fit}setsar=1,setpts=(PTS-STARTPTS)/{speed:.3},fps={fps},",);
        if (clip.animation == "zoomIn" || clip.animation == "zoomOut") && dur > 0.0 {
            // Basic keyframe preset via zoompan (mirror of Dart):
            // pre-scale 2x, z ramps 1.0<->1.5 over the frame count.
            let frames = ((dur * fps as f64).round() as i64).clamp(1, 1 << 30);
            let z = if clip.animation == "zoomIn" {
                format!("min(1+0.5*on/{frames}\\,1.5)")
            } else {
                format!("max(1.5-0.5*on/{frames}\\,1)")
            };
            chain.push_str(&format!(
                "scale=iw*2:ih*2,zoompan=z='{z}':d=1:x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':s={width}x{height}:fps={fps},"
            ));
        }
        chain.push_str(filter_chain(&clip.filter));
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
        let sticker = escape_drawtext(&clip.sticker);
        if !sticker.is_empty() {
            let pos = match clip.sticker_position.as_str() {
                "topLeft" => "x=w/24:y=h/24",
                "bottomRight" => "x=w-text_w-w/24:y=h-text_h-h/8",
                "center" => "x=(w-text_w)/2:y=(h-text_h)/2",
                _ => "x=w-text_w-w/24:y=h/24",
            };
            chain.push_str(&format!(
                "drawtext=text='{sticker}':fontsize=h/8:fontcolor=white:borderw=2:bordercolor=black@0.7:{pos},"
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
        if clip.noise_reduction {
            chain.push_str(",afftdn=nr=12:nf=-25");
        }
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
        // ASS force_style per caption style preset (mirror of Dart
        // CaptionStylePreset.forceStyle; colours are &HAABBGGRR).
        let force_style = match settings.caption_style.as_str() {
            "largeYellow" => {
                "FontSize=24,PrimaryColour=&H0000FFFF,OutlineColour=&H80000000,BorderStyle=1,Outline=2,Bold=1,Alignment=2,MarginV=32"
            }
            "topWhite" => {
                "FontSize=16,PrimaryColour=&HFFFFFF,OutlineColour=&H80000000,BorderStyle=1,Outline=2,Bold=0,Alignment=8,MarginV=24"
            }
            "centerCyan" => {
                "FontSize=22,PrimaryColour=&H00FFE500,OutlineColour=&H80000000,BorderStyle=1,Outline=3,Bold=1,Alignment=5,MarginV=0"
            }
            _ => {
                "FontSize=18,PrimaryColour=&HFFFFFF,OutlineColour=&H80000000,BorderStyle=1,Outline=2,Bold=0,Alignment=2,MarginV=24"
            }
        };
        format!("subtitles=filename='{escaped}':force_style='{force_style}'")
    };

    let has_music = !settings.background_track_path.trim().is_empty();
    let project = Project {
        name: String::new(),
        clips: clips.to_vec(),
    };
    let transitions = project.transition_durations();
    let total_duration = project.total_duration();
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
        || clips
            .iter()
            .any(|c| !c.has_audio || c.is_image() || c.is_frozen());
    if use_complex {
        let mut chains: Vec<String> = Vec::new();
        for (i, clip) in clips.iter().enumerate() {
            chains.push(format!("[{i}:v]{}[v{i}]", video_chain(clip)));
            if clip.has_audio && !clip.is_frozen() {
                chains.push(format!("[{i}:a]{}[a{i}]", audio_chain(clip)));
            } else {
                chains.push(format!("{}[a{i}]", silence_chain(clip)));
            }
        }
        let mut video_label = "v0".to_string();
        let mut audio_label = "a0".to_string();
        if clips.len() > 1 && transitions.iter().all(|d| *d == 0.0) {
            let inputs: String = (0..clips.len()).map(|i| format!("[v{i}][a{i}]")).collect();
            chains.push(format!("{inputs}concat=n={}:v=1:a=1[v][a]", clips.len()));
            video_label = "v".to_string();
            audio_label = "a".to_string();
        } else if clips.len() > 1 {
            // Pairwise xfade+acrossfade / concat join, mirroring Dart.
            let mut acc = clips[0].duration();
            for i in 1..clips.len() {
                let d = transitions[i];
                if d > 0.0 {
                    chains.push(format!(
                        "[{video_label}][v{i}]xfade=transition={}:duration={d:.3}:offset={:.3}[xv{i}]",
                        xfade_name(&clips[i].transition_in),
                        acc - d
                    ));
                    chains.push(format!("[{audio_label}][a{i}]acrossfade=d={d:.3}[xa{i}]"));
                    acc += clips[i].duration() - d;
                } else {
                    chains.push(format!("[{video_label}][v{i}]concat=n=2:v=1:a=0[xv{i}]"));
                    chains.push(format!("[{audio_label}][a{i}]concat=n=2:v=0:a=1[xa{i}]"));
                    acc += clips[i].duration();
                }
                video_label = format!("xv{i}");
                audio_label = format!("xa{i}");
            }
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
            caption_style: "classic".to_string(),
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
    fn xfade_acrossfade_sticker_freeze_plan() {
        let mut a = Clip::new("a", "A", "/tmp/a.mp4", 4.0);
        a.sticker = "HI".into();
        let mut b = Clip::new("b", "B", "/tmp/b.mp4", 4.0);
        b.transition_in = "fade".into();
        b.transition_duration = 1.0;
        let mut c = Clip::new("c", "C", "/tmp/c.mp4", 4.0);
        c.freeze_frame = true;
        c.freeze_duration = 2.0;
        let settings = ExportSettings {
            background_track_path: "/tmp/m.mp3".into(),
            ..Default::default()
        };
        let joined = export_plan(&[a, b, c], &settings, "out.mp4").join(" ");
        assert!(
            joined.contains("[v0][v1]xfade=transition=fade:duration=1.000:offset=3.000[xv1]"),
            "{joined}"
        );
        assert!(
            joined.contains("[a0][a1]acrossfade=d=1.000[xa1]"),
            "{joined}"
        );
        assert!(
            joined.contains("trim=start_frame=0:end_frame=1"),
            "{joined}"
        );
        assert!(joined.contains("drawtext=text='HI'"), "{joined}");
        // total = 4 + 3 + 2 = 9 -> music trim.
        assert!(joined.contains("atrim=0:9.000"), "{joined}");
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
    #[test]
    fn caption_style_denoise_zoom_plan() {
        let mut a = Clip::new("a", "A", "/tmp/a.mp4", 4.0);
        a.noise_reduction = true;
        a.animation = "zoomIn".into();
        let mut b = Clip::new("b", "B", "/tmp/b.mp4", 4.0);
        b.animation = "zoomOut".into();
        let settings = ExportSettings {
            width: 320,
            height: 240,
            burn_in_srt_path: "/tmp/caps.srt".into(),
            caption_style: "largeYellow".into(),
            ..Default::default()
        };
        let joined = export_plan(&[a, b], &settings, "out.mp4").join(" ");
        assert!(joined.contains("afftdn=nr=12:nf=-25"), "{joined}");
        // 4s * 30fps = 120 frames.
        assert!(
            joined.contains(r"zoompan=z='min(1+0.5*on/120\,1.5)'"),
            "{joined}"
        );
        assert!(joined.contains(r"max(1.5-0.5*on/120\,1)"), "{joined}");
        assert!(joined.contains("s=320x240:fps=30"), "{joined}");
        assert!(
            joined.contains("force_style='FontSize=24,PrimaryColour=&H0000FFFF"),
            "{joined}"
        );
        assert!(joined.contains("Alignment=2,MarginV=32"), "{joined}");
        // Defaults: no afftdn/zoompan, classic style.
        let plain = export_plan(
            &[Clip::new("a", "A", "/tmp/a.mp4", 4.0)],
            &ExportSettings {
                burn_in_srt_path: "/tmp/caps.srt".into(),
                ..Default::default()
            },
            "out.mp4",
        )
        .join(" ");
        assert!(!plain.contains("afftdn"), "{plain}");
        assert!(!plain.contains("zoompan"), "{plain}");
        assert!(plain.contains("FontSize=18"), "{plain}");
    }
    #[test]
    fn audio_track_chain_delays_and_trims() {
        let track = AudioTrack {
            source_path: "/tmp/voice.wav".into(),
            volume: 1.0,
            start_offset: 2.5,
            loop_track: false,
        };
        let chain = audio_track_chain(3, &track, 10.0, "trk0");
        assert!(chain.contains("adelay=2500|2500"), "{chain}");
        assert!(chain.contains("atrim=0:7.500"), "{chain}");
        assert!(chain.starts_with("[3:a]"), "{chain}");
    }
    #[test]
    fn keyframe_chain_scale_position_opacity() {
        let ks = vec![
            Keyframe {
                time: 0.0,
                scale: 1.0,
                offset_x: 0.0,
                offset_y: 0.0,
                opacity: 1.0,
            },
            Keyframe {
                time: 2.0,
                scale: 2.0,
                offset_x: 0.25,
                offset_y: -0.5,
                opacity: 0.5,
            },
        ];
        let chain = keyframe_filter_chain(&ks, 320, 240);
        assert!(chain.contains("pad=960:720"), "{chain}");
        assert!(chain.contains("eval=frame"), "{chain}");
        assert!(chain.contains("crop=320:240"), "{chain}");
        assert!(chain.contains("geq="), "{chain}");
        assert!(keyframe_filter_chain(&[], 320, 240).is_empty());
        let identity = vec![Keyframe {
            time: 0.0,
            scale: 1.0,
            offset_x: 0.0,
            offset_y: 0.0,
            opacity: 1.0,
        }];
        assert!(keyframe_filter_chain(&identity, 320, 240).is_empty());
    }
}
