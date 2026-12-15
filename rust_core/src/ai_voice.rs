//! Offline Burmese AI voice groundwork: on-device TTS, no API.
//!
//! Pipeline (all local): typed Burmese/English text -> normalized here
//! -> a local ONNX TTS runner (Nara Mini v1, Apache-2.0, Shoon voice
//! pinned in the catalog) synthesizes a WAV -> the WAV is probed for
//! its real duration and added as a timeline voice clip. No cloud TTS
//! endpoint is ever used. Meta MMS-TTS Burmese stays CC BY-NC flagged
//! and is never the commercial default. Nothing here fabricates audio.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NaraVoice {
    Shoon,
    Thazin,
    KoBanyar,
    HtetMyat,
}

impl NaraVoice {
    pub fn id(self) -> &'static str {
        match self {
            NaraVoice::Shoon => "shoon",
            NaraVoice::Thazin => "thazin",
            NaraVoice::KoBanyar => "ko-banyar",
            NaraVoice::HtetMyat => "htet-myat",
        }
    }
    pub fn model_id(self) -> &'static str {
        match self {
            NaraVoice::Shoon => "nara-mini-shoon",
            NaraVoice::Thazin => "nara-mini-thazin",
            NaraVoice::KoBanyar => "nara-mini-ko-banyar",
            NaraVoice::HtetMyat => "nara-mini-htet-myat",
        }
    }
}

fn digit_word(c: char) -> Option<&'static str> {
    Some(match c {
        '0' | '၀' => "သုည",
        '1' | '၁' => "တစ်",
        '2' | '၂' => "နှစ်",
        '3' | '၃' => "သုံး",
        '4' | '၄' => "လေး",
        '5' | '၅' => "ငါး",
        '6' | '၆' => "ခြောက်",
        '7' | '၇' => "ခုနစ်",
        '8' | '၈' => "ရှစ်",
        '9' | '၉' => "ကိုး",
        _ => return None,
    })
}

fn is_digit(c: char) -> bool {
    c.is_ascii_digit() || ('၀'..='၉').contains(&c)
}

/// Conservative Burmese text normalization, mirroring
/// `lib/core/ai_voice.dart`: collapse whitespace, map `။`/`၊` to
/// `.`/`,`, spell 5+ digit or mixed-script digit runs digit-by-digit
/// (short numbers are left for the model's own Burmese number
/// reading), tidy punctuation spacing. Empty in, empty out.
pub fn normalize_burmese_text(input: &str) -> String {
    let collapsed = input.split_whitespace().collect::<Vec<_>>().join(" ");
    let mapped: String = collapsed
        .chars()
        .map(|c| match c {
            '။' => '.',
            '၊' => ',',
            _ => c,
        })
        .collect();
    let chars: Vec<char> = mapped.chars().collect();
    let mut out = String::new();
    let mut i = 0;
    while i < chars.len() {
        if is_digit(chars[i]) {
            let start = i;
            while i < chars.len() && is_digit(chars[i]) {
                i += 1;
            }
            let run = &chars[start..i];
            let mixed = run.iter().any(|c| c.is_ascii_digit())
                && run.iter().any(|c| ('၀'..='၉').contains(c));
            if run.len() < 5 && !mixed {
                out.extend(run.iter());
            } else {
                let words: Vec<&str> = run.iter().filter_map(|c| digit_word(*c)).collect();
                out.push_str(&words.join(" "));
            }
        } else {
            out.push(chars[i]);
            i += 1;
        }
    }
    // No space before sentence punctuation, one space after.
    let mut tidy = String::new();
    let mut prev_space = false;
    for c in out.chars() {
        if c == ' ' {
            prev_space = true;
            continue;
        }
        if prev_space && !matches!(c, '.' | ',' | '!' | '?') && !tidy.is_empty() {
            tidy.push(' ');
        }
        prev_space = false;
        tidy.push(c);
        if matches!(c, '.' | ',' | '!' | '?') {
            prev_space = true;
        }
    }
    tidy.trim().to_string()
}

/// Split normalized text into synthesis chunks on sentence boundaries.
pub fn split_voice_sentences(normalized: &str) -> Vec<String> {
    let mut chunks = Vec::new();
    let mut current = String::new();
    let chars: Vec<char> = normalized.chars().collect();
    for (idx, c) in chars.iter().enumerate() {
        current.push(*c);
        if matches!(c, '.' | '!' | '?') && chars.get(idx + 1).map(|n| *n == ' ').unwrap_or(false) {
            let chunk = current.trim().to_string();
            if !chunk.is_empty() {
                chunks.push(chunk);
            }
            current = String::new();
        }
    }
    let last = current.trim().to_string();
    if !last.is_empty() {
        chunks.push(last);
    }
    chunks
}

/// Argument list for the ONNX TTS sidecar.
pub fn tts_args(
    model_path: &str,
    voice: NaraVoice,
    text: &str,
    output_wav_path: &str,
) -> Result<Vec<String>, String> {
    if text.trim().is_empty() {
        return Err("text to speak must not be empty".to_string());
    }
    Ok(vec![
        "--model".to_string(),
        model_path.to_string(),
        "--voice".to_string(),
        voice.id().to_string(),
        "--text".to_string(),
        text.to_string(),
        "--output".to_string(),
        output_wav_path.to_string(),
    ])
}

/// Validate a probed voice-WAV duration before it becomes a clip.
/// Unknown/non-positive durations are refused, never guessed.
pub fn validate_voice_duration(duration_seconds: Option<f64>) -> Result<f64, String> {
    match duration_seconds {
        Some(d) if d.is_finite() && d > 0.0 => Ok(d),
        _ => Err("voice WAV duration is unknown — probe the file before adding it".to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_maps_punctuation_and_whitespace() {
        assert_eq!(
            normalize_burmese_text("  မင်္ဂလာပါ။\nနေကောင်းလား၊  ကျေးဇူး "),
            "မင်္ဂလာပါ. နေကောင်းလား, ကျေးဇူး"
        );
        assert_eq!(normalize_burmese_text("   "), "");
    }

    #[test]
    fn normalize_spells_long_digit_runs_only() {
        // Year-like short run left for the model's number reading.
        assert_eq!(normalize_burmese_text("၂၀၂၆ ခုနှစ်"), "၂၀၂၆ ခုနှစ်");
        // Phone-style run spelled digit by digit.
        assert_eq!(normalize_burmese_text("09 12345"), "09 တစ် နှစ် သုံး လေး ငါး");
    }

    #[test]
    fn split_sentences_drops_empty() {
        assert_eq!(
            split_voice_sentences("တစ်ကြောင်း. နောက်တစ်ကြောင်း!"),
            vec!["တစ်ကြောင်း.".to_string(), "နောက်တစ်ကြောင်း!".to_string()]
        );
        assert!(split_voice_sentences("").is_empty());
    }

    #[test]
    fn tts_args_and_duration_validation() {
        let args = tts_args("/m/shoon.nara", NaraVoice::Shoon, "မင်္ဂလာပါ", "/o.wav").unwrap();
        assert_eq!(args[3], "shoon");
        assert!(tts_args("/m", NaraVoice::Shoon, "  ", "/o.wav").is_err());
        assert_eq!(validate_voice_duration(Some(2.5)).unwrap(), 2.5);
        assert!(validate_voice_duration(None).is_err());
        assert!(validate_voice_duration(Some(0.0)).is_err());
        assert_eq!(NaraVoice::Shoon.model_id(), "nara-mini-shoon");
    }
}
