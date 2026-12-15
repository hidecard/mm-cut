//! Auto-caption groundwork: on-device Whisper, no API.
//!
//! Pipeline (all local): timeline clips -> FFmpeg extracts 16 kHz mono
//! WAV -> whisper.cpp transcribes with the installed ggml model -> cues
//! land in the caption editor. This module owns the pure plan builders
//! and the whisper JSON parser so Dart and Rust behave identically;
//! process execution stays a platform concern. Nothing here fabricates
//! cues: malformed transcripts are errors.

use crate::caption::CaptionCue;
use crate::timeline::Clip;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CaptionLanguage {
    Auto,
    Burmese,
    English,
}

impl CaptionLanguage {
    /// whisper.cpp `-l` language code.
    pub fn code(&self) -> &'static str {
        match self {
            CaptionLanguage::Auto => "auto",
            CaptionLanguage::Burmese => "my",
            CaptionLanguage::English => "en",
        }
    }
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

/// FFmpeg argument list extracting timeline audio as the 16 kHz mono
/// PCM WAV whisper.cpp expects. Each clip contributes its trimmed
/// window; clips concatenate in timeline order.
pub fn audio_extraction_plan(clips: &[Clip], output_wav_path: &str) -> Result<Vec<String>, String> {
    if clips.is_empty() {
        return Err("auto caption needs at least one clip".to_string());
    }
    let mut args: Vec<String> = vec!["-y".to_string()];
    for clip in clips {
        args.push("-i".to_string());
        args.push(clip.source_path.clone());
    }
    let mut filters: Vec<String> = Vec::new();
    for (i, clip) in clips.iter().enumerate() {
        filters.push(format!(
            "[{i}:a]atrim=start={}:end={},asetpts=PTS-STARTPTS,\
             aresample=16000,aformat=sample_fmts=s16:channel_layouts=mono[a{i}]",
            num(clip.trim_start),
            num(clip.trim_end)
        ));
    }
    let labels: String = (0..clips.len()).map(|i| format!("[a{i}]")).collect();
    filters.push(format!("{labels}concat=n={}:v=0:a=1[aout]", clips.len()));
    args.extend([
        "-filter_complex".to_string(),
        filters.join(";"),
        "-map".to_string(),
        "[aout]".to_string(),
        "-ac".to_string(),
        "1".to_string(),
        "-ar".to_string(),
        "16000".to_string(),
        "-c:a".to_string(),
        "pcm_s16le".to_string(),
        output_wav_path.to_string(),
    ]);
    Ok(args)
}

/// whisper.cpp CLI arguments: JSON output (`-oj`) so segment offsets
/// come back as data.
pub fn whisper_args(
    model_path: &str,
    wav_path: &str,
    output_base_path: &str,
    language: CaptionLanguage,
) -> Vec<String> {
    vec![
        "-m".into(),
        model_path.into(),
        "-f".into(),
        wav_path.into(),
        "-l".into(),
        language.code().into(),
        "-oj".into(),
        "-of".into(),
        output_base_path.into(),
        "-np".into(),
    ]
}

/// Parse whisper.cpp `-oj` JSON into caption cues.
///
/// Format: `{"transcription":[{"offsets":{"from":0,"to":2400},
/// "text":" ..."}]}` with offsets in milliseconds. Pure-std minimal
/// extraction: finds each segment's offsets + text in order. Empty
/// segments are dropped; malformed input is an error, never invented
/// cues. (The Dart side uses a real JSON parser; both are pinned by
/// the same fixture tests.)
pub fn parse_whisper_json(json: &str) -> Result<Vec<CaptionCue>, String> {
    let Some(start) = json.find("\"transcription\"") else {
        return Err("whisper output has no transcription list".to_string());
    };
    let body = &json[start..];
    let mut cues = Vec::new();
    let mut rest = body;
    while let Some(off_pos) = rest.find("\"offsets\"") {
        let seg = &rest[off_pos..];
        let Some(from) = extract_number(seg, "\"from\"") else {
            break;
        };
        let Some(to) = extract_number(seg, "\"to\"") else {
            break;
        };
        let Some(text) = extract_string(seg, "\"text\"") else {
            break;
        };
        let text = text.trim().to_string();
        if !text.is_empty() && to > from {
            cues.push(CaptionCue {
                id: format!("auto-{}", cues.len() + 1),
                start: from / 1000.0,
                end: to / 1000.0,
                text,
            });
        }
        // Advance past this segment's text value.
        let advance = seg.find("\"text\"").unwrap_or(0) + 6;
        rest = &seg[advance..];
    }
    if cues.is_empty() && !body.contains("\"offsets\"") {
        // Empty transcription list is valid (silence); anything else
        // without offsets is malformed.
        if body.contains('[') && body.contains(']') {
            return Ok(cues);
        }
        return Err("whisper output is malformed".to_string());
    }
    cues.sort_by(|a, b| a.start.partial_cmp(&b.start).unwrap());
    Ok(cues)
}

fn extract_number(seg: &str, key: &str) -> Option<f64> {
    let pos = seg.find(key)? + key.len();
    let tail = seg[pos..].trim_start_matches([':', ' ', '\t', '\n', '\r']);
    let end = tail
        .find(|c: char| !(c.is_ascii_digit() || c == '.' || c == '-'))
        .unwrap_or(tail.len());
    tail[..end].parse().ok()
}

fn extract_string(seg: &str, key: &str) -> Option<String> {
    let pos = seg.find(key)? + key.len();
    let tail = seg[pos..].trim_start_matches([':', ' ', '\t', '\n', '\r']);
    let tail = tail.strip_prefix('"')?;
    let mut out = String::new();
    let mut chars = tail.chars();
    while let Some(c) = chars.next() {
        match c {
            '"' => return Some(out),
            '\\' => match chars.next()? {
                'n' => out.push('\n'),
                't' => out.push('\t'),
                'r' => out.push('\r'),
                '"' => out.push('"'),
                '\\' => out.push('\\'),
                '/' => out.push('/'),
                'u' => {
                    let hex: String = chars.by_ref().take(4).collect();
                    let code = u32::from_str_radix(&hex, 16).ok()?;
                    out.push(char::from_u32(code)?);
                }
                other => out.push(other),
            },
            c => out.push(c),
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn clip(id: &str, path: &str, dur: f64, start: f64, end: f64) -> Clip {
        Clip {
            id: id.to_string(),
            name: id.to_string(),
            source_path: path.to_string(),
            source_duration: dur,
            trim_start: start,
            trim_end: end,
            speed: 1.0,
            volume: 1.0,
            filter: "none".to_string(),
            fade_in: 0.0,
            fade_out: 0.0,
            text_overlay: String::new(),
            has_audio: true,
            kind: "video".to_string(),
            image_duration: 3.0,
            rotation_deg: 0,
            flip_h: false,
            flip_v: false,
            reversed: false,
            transition_in: "none".to_string(),
            transition_duration: 0.5,
            sticker: String::new(),
            sticker_position: "topRight".to_string(),
            freeze_frame: false,
            freeze_duration: 2.0,
            noise_reduction: false,
            animation: "none".to_string(),
        }
    }

    #[test]
    fn extraction_plan_is_16k_mono_wav_with_trims() {
        let clips = vec![
            clip("a", "/tmp/a.mp4", 20.0, 2.0, 10.0),
            clip("b", "/tmp/b.mp4", 30.0, 0.0, 5.5),
        ];
        let plan = audio_extraction_plan(&clips, "/tmp/out.wav").unwrap();
        let joined = plan.join(" ");
        assert!(joined.contains("-i /tmp/a.mp4 -i /tmp/b.mp4"));
        assert!(joined.contains("atrim=start=2:end=10"));
        assert!(joined.contains("atrim=start=0:end=5.5"));
        assert!(joined.contains("concat=n=2:v=0:a=1"));
        assert!(joined.contains("-ac 1 -ar 16000 -c:a pcm_s16le /tmp/out.wav"));
        assert!(audio_extraction_plan(&[], "/tmp/out.wav").is_err());
    }

    #[test]
    fn whisper_args_carry_language_and_json_output() {
        let args = whisper_args(
            "models/whisper-base/ggml-base.bin",
            "/tmp/out.wav",
            "/tmp/transcript",
            CaptionLanguage::Burmese,
        );
        assert_eq!(
            args,
            vec![
                "-m",
                "models/whisper-base/ggml-base.bin",
                "-f",
                "/tmp/out.wav",
                "-l",
                "my",
                "-oj",
                "-of",
                "/tmp/transcript",
                "-np"
            ]
        );
        assert_eq!(CaptionLanguage::Auto.code(), "auto");
        assert_eq!(CaptionLanguage::English.code(), "en");
    }

    #[test]
    fn parse_whisper_json_segments() {
        let json = r#"{"transcription":[
            {"timestamps":{"from":"00:00:00,000","to":"00:00:02,400"},
             "offsets":{"from":0,"to":2400},"text":" Hello world."},
            {"offsets":{"from":2400,"to":4000},"text":"  "},
            {"offsets":{"from":4000,"to":6500},"text":" Second line."}
        ]}"#;
        let cues = parse_whisper_json(json).unwrap();
        assert_eq!(cues.len(), 2);
        assert_eq!(cues[0].start, 0.0);
        assert_eq!(cues[0].end, 2.4);
        assert_eq!(cues[0].text, "Hello world.");
        assert_eq!(cues[1].start, 4.0);
        assert_eq!(cues[1].text, "Second line.");
    }

    #[test]
    fn parse_whisper_json_rejects_garbage() {
        assert!(parse_whisper_json("not json").is_err());
        assert!(parse_whisper_json("{}").is_err());
        assert_eq!(
            parse_whisper_json(r#"{"transcription":[]}"#).unwrap().len(),
            0
        );
    }
}
