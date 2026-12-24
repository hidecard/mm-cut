//! Mm Cut ONNX sidecar runners (skeleton + pure processing math).
//!
//! Two binaries share this crate:
//! - `mm-cut-matting --model u2netp.onnx --input <framesDir> --output <matteDir>`
//! - `mm-cut-tts --model <voice.nara> --voice <id> --text <text> --output <out.wav>`
//!
//! These argument shapes are exactly what the Dart core builds
//! (`mattingArgs` / `ttsArgs`). Inference itself sits behind the
//! `ort` cargo feature (ONNX Runtime, MIT). A build without it
//! parses and validates everything, then refuses with a clear
//! message — it never fakes a matte or a voice.

pub mod asr;
pub mod g2p;
mod g2p_data;
pub mod nara;
pub mod piper;
pub mod wav;

#[cfg(feature = "ort")]
pub mod asr_engine;
#[cfg(feature = "ort")]
pub mod matting;
#[cfg(feature = "ort")]
pub mod tts;

/// U²-Net portable input size (square).
pub const U2NETP_INPUT: usize = 320;

/// ImageNet-style normalization U²-Net was trained with.
pub const U2NET_MEAN: [f32; 3] = [0.485, 0.456, 0.406];
pub const U2NET_STD: [f32; 3] = [0.229, 0.224, 0.225];

#[derive(Debug, PartialEq)]
pub struct MattingArgs {
    pub model: String,
    pub input_dir: String,
    pub output_dir: String,
}

#[derive(Debug, PartialEq)]
pub struct AsrArgs {
    pub model: String,
    pub vocab: String,
    pub wav: String,
    pub output_json: String,
}

#[derive(Debug, PartialEq)]
pub struct TtsArgs {
    pub model: String,
    pub voice: String,
    pub text: String,
    pub output_wav: String,
    /// Piper voice config JSON (English voice only).
    pub config: Option<String>,
    /// CMUdict file (English voice only).
    pub dict: Option<String>,
}

fn take_flag(args: &[String], flag: &str) -> Result<String, String> {
    let pos = args
        .iter()
        .position(|a| a == flag)
        .ok_or_else(|| format!("missing required {flag}"))?;
    args.get(pos + 1)
        .filter(|v| !v.is_empty())
        .cloned()
        .ok_or_else(|| format!("{flag} needs a value"))
}

pub fn parse_matting_args(args: &[String]) -> Result<MattingArgs, String> {
    Ok(MattingArgs {
        model: take_flag(args, "--model")?,
        input_dir: take_flag(args, "--input")?,
        output_dir: take_flag(args, "--output")?,
    })
}

pub fn parse_tts_args(args: &[String]) -> Result<TtsArgs, String> {
    let parsed = TtsArgs {
        model: take_flag(args, "--model")?,
        voice: take_flag(args, "--voice")?,
        text: take_flag(args, "--text")?,
        output_wav: take_flag(args, "--output")?,
        config: take_flag(args, "--config").ok(),
        dict: take_flag(args, "--dict").ok(),
    };
    if parsed.text.trim().is_empty() {
        return Err("--text must not be empty".into());
    }
    Ok(parsed)
}

/// Bilinear resize of an interleaved RGB image to `dst_w`x`dst_h`.
/// Pure math, used to fit frames to the u2netp 320x320 input and to
/// scale the predicted mask back to frame size.
pub fn resize_rgb_bilinear(
    src: &[u8],
    src_w: usize,
    src_h: usize,
    dst_w: usize,
    dst_h: usize,
) -> Result<Vec<u8>, String> {
    if src_w == 0 || src_h == 0 || dst_w == 0 || dst_h == 0 {
        return Err("image dimensions must be positive".into());
    }
    if src.len() != src_w * src_h * 3 {
        return Err(format!(
            "expected {} RGB bytes, got {}",
            src_w * src_h * 3,
            src.len()
        ));
    }
    let mut dst = vec![0u8; dst_w * dst_h * 3];
    for y in 0..dst_h {
        let sy = (y as f32 + 0.5) * src_h as f32 / dst_h as f32 - 0.5;
        let y0 = sy.floor().clamp(0.0, (src_h - 1) as f32) as usize;
        let y1 = (y0 + 1).min(src_h - 1);
        let fy = (sy - y0 as f32).clamp(0.0, 1.0);
        for x in 0..dst_w {
            let sx = (x as f32 + 0.5) * src_w as f32 / dst_w as f32 - 0.5;
            let x0 = sx.floor().clamp(0.0, (src_w - 1) as f32) as usize;
            let x1 = (x0 + 1).min(src_w - 1);
            let fx = (sx - x0 as f32).clamp(0.0, 1.0);
            for c in 0..3 {
                let p = |xx: usize, yy: usize| src[(yy * src_w + xx) * 3 + c] as f32;
                let top = p(x0, y0) * (1.0 - fx) + p(x1, y0) * fx;
                let bottom = p(x0, y1) * (1.0 - fx) + p(x1, y1) * fx;
                dst[(y * dst_w + x) * 3 + c] =
                    (top * (1.0 - fy) + bottom * fy).round().clamp(0.0, 255.0) as u8;
            }
        }
    }
    Ok(dst)
}

/// Interleaved RGB bytes -> CHW f32 tensor normalized for U²-Net.
pub fn parse_asr_args(args: &[String]) -> Result<AsrArgs, String> {
    Ok(AsrArgs {
        model: take_flag(args, "--model")?,
        vocab: take_flag(args, "--vocab")?,
        wav: take_flag(args, "--wav")?,
        output_json: take_flag(args, "--output")?,
    })
}

/// JSON for caption segments: {"segments":[{"startMs":..,"endMs":..,"text":".."}]}
pub fn segments_json(segments: &[crate::asr::Segment]) -> String {
    let mut out = String::from("{\"segments\":[");
    for (i, s) in segments.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        let words: Vec<String> = s
            .words
            .iter()
            .map(|w| {
                format!(
                    "{{\"startMs\":{},\"endMs\":{},\"text\":\"{}\"}}",
                    w.start_ms,
                    w.end_ms,
                    json_escape(&w.text)
                )
            })
            .collect();
        out.push_str(&format!(
            "{{\"startMs\":{},\"endMs\":{},\"text\":\"{}\",\"words\":[{}]}}",
            s.start_ms,
            s.end_ms,
            json_escape(&s.text),
            words.join(",")
        ));
    }
    out.push_str("]}");
    out
}

fn json_escape(s: &str) -> String {
    let mut out = String::new();
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

/// Matches the reference/rembg preprocessing: divide by the image's
/// maximum pixel value (not 255), then per-channel ImageNet mean/std
/// (mean 0.485/0.456/0.406, std 0.229/0.224/0.225).
pub fn u2net_normalize_chw(rgb: &[u8], width: usize, height: usize) -> Result<Vec<f32>, String> {
    if rgb.len() != width * height * 3 {
        return Err("RGB byte length does not match dimensions".into());
    }
    let max = rgb.iter().copied().max().unwrap_or(0) as f32;
    let scale = if max > 0.0 { max } else { 255.0 };
    let plane = width * height;
    let mut out = vec![0f32; plane * 3];
    for i in 0..plane {
        for c in 0..3 {
            let v = rgb[i * 3 + c] as f32 / scale;
            out[c * plane + i] = (v - U2NET_MEAN[c]) / U2NET_STD[c];
        }
    }
    Ok(out)
}

/// Bilinear resize of a single-channel (grayscale) image; scales the
/// 320x320 predicted mask back to the original frame size.
pub fn resize_gray_bilinear(
    src: &[u8],
    src_w: usize,
    src_h: usize,
    dst_w: usize,
    dst_h: usize,
) -> Result<Vec<u8>, String> {
    if src_w == 0 || src_h == 0 || dst_w == 0 || dst_h == 0 {
        return Err("image dimensions must be positive".into());
    }
    if src.len() != src_w * src_h {
        return Err(format!(
            "expected {} gray bytes, got {}",
            src_w * src_h,
            src.len()
        ));
    }
    let mut dst = vec![0u8; dst_w * dst_h];
    for y in 0..dst_h {
        let sy = (y as f32 + 0.5) * src_h as f32 / dst_h as f32 - 0.5;
        let y0 = sy.floor().clamp(0.0, (src_h - 1) as f32) as usize;
        let y1 = (y0 + 1).min(src_h - 1);
        let fy = (sy - y0 as f32).clamp(0.0, 1.0);
        for x in 0..dst_w {
            let sx = (x as f32 + 0.5) * src_w as f32 / dst_w as f32 - 0.5;
            let x0 = sx.floor().clamp(0.0, (src_w - 1) as f32) as usize;
            let x1 = (x0 + 1).min(src_w - 1);
            let fx = (sx - x0 as f32).clamp(0.0, 1.0);
            let p = |xx: usize, yy: usize| src[yy * src_w + xx] as f32;
            let top = p(x0, y0) * (1.0 - fx) + p(x1, y0) * fx;
            let bottom = p(x0, y1) * (1.0 - fx) + p(x1, y1) * fx;
            dst[y * dst_w + x] = (top * (1.0 - fy) + bottom * fy).round().clamp(0.0, 255.0) as u8;
        }
    }
    Ok(dst)
}

/// Min-max normalize a raw mask to 0..255 bytes (U²-Net outputs are
/// unnormalized logits-ish maps; rembg does the same rescale).
pub fn mask_to_bytes(mask: &[f32]) -> Vec<u8> {
    if mask.is_empty() {
        return Vec::new();
    }
    let min = mask.iter().copied().fold(f32::INFINITY, f32::min);
    let max = mask.iter().copied().fold(f32::NEG_INFINITY, f32::max);
    let range = max - min;
    if !range.is_finite() || range <= 0.0 {
        return vec![0; mask.len()];
    }
    mask.iter()
        .map(|v| (((v - min) / range) * 255.0).round().clamp(0.0, 255.0) as u8)
        .collect()
}

/// Encode mono f32 samples (-1..1) as a 16-bit PCM WAV byte vector.
/// The TTS runner writes exactly this; duration probing in the app
/// reads the header back, so it must be a real WAV.
pub fn encode_wav_pcm16(samples: &[f32], sample_rate: u32) -> Vec<u8> {
    let data_len = (samples.len() * 2) as u32;
    let mut out = Vec::with_capacity(44 + data_len as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data_len).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    out.extend_from_slice(&16u32.to_le_bytes()); // fmt chunk size
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM
    out.extend_from_slice(&1u16.to_le_bytes()); // mono
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&(sample_rate * 2).to_le_bytes()); // byte rate
    out.extend_from_slice(&2u16.to_le_bytes()); // block align
    out.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_len.to_le_bytes());
    for s in samples {
        let v = (s.clamp(-1.0, 1.0) * i16::MAX as f32).round() as i16;
        out.extend_from_slice(&v.to_le_bytes());
    }
    out
}

/// Why this build cannot run inference, or `None` when it can.
pub fn inference_blocker() -> Option<&'static str> {
    #[cfg(feature = "ort")]
    {
        None
    }
    #[cfg(not(feature = "ort"))]
    {
        Some(
            "this mm-cut-onnx-runner build has no ONNX Runtime linked \
             (built without the `ort` feature); refusing to fake AI output",
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(v: &[&str]) -> Vec<String> {
        v.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn parses_dart_core_arg_shapes() {
        let m = parse_matting_args(&args(&[
            "--model",
            "u2netp.onnx",
            "--input",
            "frames",
            "--output",
            "mattes",
        ]))
        .unwrap();
        assert_eq!(m.model, "u2netp.onnx");
        let t = parse_tts_args(&args(&[
            "--model",
            "shoon.nara",
            "--voice",
            "shoon",
            "--text",
            "မင်္ဂလာပါ",
            "--output",
            "voice.wav",
        ]))
        .unwrap();
        assert_eq!(t.voice, "shoon");
        assert!(parse_matting_args(&args(&["--model", "x"])).is_err());
        assert!(parse_tts_args(&args(&[
            "--model", "x", "--voice", "v", "--text", "  ", "--output", "o.wav",
        ]))
        .is_err());
    }

    #[test]
    fn resize_and_normalize() {
        // 2x1 red/green -> 1x1 midpoint.
        let px = resize_rgb_bilinear(&[255, 0, 0, 0, 255, 0], 2, 1, 1, 1).unwrap();
        assert_eq!(px, vec![128, 128, 0]);
        assert!(resize_rgb_bilinear(&[0; 3], 2, 2, 1, 1).is_err());
        let chw = u2net_normalize_chw(&[255, 0, 0], 1, 1).unwrap();
        assert!((chw[0] - (1.0 - U2NET_MEAN[0]) / U2NET_STD[0]).abs() < 1e-6);
        assert_eq!(chw.len(), 3);
        // Reference preprocessing divides by the image max, not 255:
        // a lone 128-red pixel normalizes like 255-red.
        let chw128 = u2net_normalize_chw(&[128, 0, 0], 1, 1).unwrap();
        assert!((chw128[0] - chw[0]).abs() < 1e-6);
        // Gray resize: 2x1 [0,255] -> 1x1 midpoint.
        assert_eq!(
            resize_gray_bilinear(&[0, 255], 2, 1, 1, 1).unwrap(),
            vec![128]
        );
        assert!(resize_gray_bilinear(&[0; 3], 2, 2, 1, 1).is_err());
    }

    #[test]
    fn mask_rescale() {
        assert_eq!(mask_to_bytes(&[0.0, 0.5, 1.0]), vec![0, 128, 255]);
        assert_eq!(mask_to_bytes(&[2.0, 2.0]), vec![0, 0]);
        assert!(mask_to_bytes(&[]).is_empty());
    }

    #[test]
    fn wav_header_is_real() {
        let wav = encode_wav_pcm16(&[0.0, 1.0, -1.0], 24000);
        assert_eq!(&wav[0..4], b"RIFF");
        assert_eq!(&wav[8..12], b"WAVE");
        assert_eq!(wav.len(), 44 + 6);
        assert_eq!(u32::from_le_bytes(wav[24..28].try_into().unwrap()), 24000);
    }

    #[test]
    fn blocker_matches_feature() {
        #[cfg(not(feature = "ort"))]
        assert!(inference_blocker().is_some());
        #[cfg(feature = "ort")]
        assert!(inference_blocker().is_none());
    }
}
