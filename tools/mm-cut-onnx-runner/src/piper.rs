//! Piper English voice support (pure std, unit-tested offline).
//!
//! The pinned voice is `en_US-ljspeech-medium` (LJ Speech dataset,
//! public domain; trained from scratch — see docs/ai-models.md).
//! Piper voices normally phonemize with espeak-ng (GPL); Mm Cut does
//! NOT bundle espeak-ng. Instead English text is phonemized with the
//! CMU Pronouncing Dictionary (BSD-2-Clause, downloaded as a pinned
//! catalog file): ARPAbet -> espeak-style IPA symbols -> the voice
//! config's `phoneme_id_map`. Words missing from CMUdict fall back
//! to suffix stripping, then letter-name spelling — honest
//! degradation, never fabricated audio. Numbers are spelled out.

use crate::nara::{parse_json, Json};
use std::collections::HashMap;

#[derive(Debug, Clone)]
pub struct PiperConfig {
    pub sample_rate: u32,
    pub noise_scale: f32,
    pub length_scale: f32,
    pub noise_w: f32,
    pub phoneme_ids: HashMap<char, i64>,
}

pub fn parse_piper_config(text: &str) -> Result<PiperConfig, String> {
    let root = parse_json(text)?;
    let obj = match &root {
        Json::Obj(o) => o,
        _ => return Err("piper config root is not an object".into()),
    };
    let get =
        |o: &[(String, Json)], k: &str| o.iter().find(|(n, _)| n == k).map(|(_, v)| v.clone());
    let sample_rate = match get(obj, "audio") {
        Some(Json::Obj(a)) => match get(&a, "sample_rate") {
            Some(Json::Num(n)) if n > 0.0 => n as u32,
            _ => return Err("piper config missing audio.sample_rate".into()),
        },
        _ => return Err("piper config missing audio object".into()),
    };
    let (mut noise_scale, mut length_scale, mut noise_w) = (0.667f32, 1.0f32, 0.333f32);
    if let Some(Json::Obj(inf)) = get(obj, "inference") {
        if let Some(Json::Num(n)) = get(&inf, "noise_scale") {
            noise_scale = n as f32;
        }
        if let Some(Json::Num(n)) = get(&inf, "length_scale") {
            length_scale = n as f32;
        }
        if let Some(Json::Num(n)) = get(&inf, "noise_w") {
            noise_w = n as f32;
        }
    }
    let mut phoneme_ids = HashMap::new();
    match get(obj, "phoneme_id_map") {
        Some(Json::Obj(map)) => {
            for (k, v) in map {
                let mut chars = k.chars();
                if let (Some(c), None) = (chars.next(), chars.next()) {
                    if let Json::Arr(ids) = v {
                        if let Some(Json::Num(id)) = ids.first() {
                            phoneme_ids.insert(c, *id as i64);
                        }
                    }
                }
            }
        }
        _ => return Err("piper config missing phoneme_id_map".into()),
    }
    if phoneme_ids.is_empty() {
        return Err("piper config phoneme_id_map is empty".into());
    }
    Ok(PiperConfig {
        sample_rate,
        noise_scale,
        length_scale,
        noise_w,
        phoneme_ids,
    })
}

/// Parse cmudict.dict: `word PH1 PH2 ...`, variants `word(2) ...`
/// (first pronunciation wins), comments start with `;;;`.
pub fn parse_cmudict(text: &str) -> HashMap<String, Vec<String>> {
    let mut dict = HashMap::new();
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with(";;;") {
            continue;
        }
        let mut parts = line.split_whitespace();
        let Some(word) = parts.next() else { continue };
        let word = word.split('(').next().unwrap_or(word).to_lowercase();
        let phones: Vec<String> = parts.map(|p| p.to_string()).collect();
        if !phones.is_empty() {
            dict.entry(word).or_insert(phones);
        }
    }
    dict
}

fn arpabet_ipa(phone: &str) -> Option<&'static str> {
    Some(match phone {
        "AA" => "ɑ",
        "AE" => "æ",
        "AH" => "ʌ",
        "AO" => "ɔ",
        "AW" => "aʊ",
        "AY" => "aɪ",
        "B" => "b",
        "CH" => "tʃ",
        "D" => "d",
        "DH" => "ð",
        "EH" => "ɛ",
        "ER" => "ɚ",
        "EY" => "eɪ",
        "F" => "f",
        "G" => "ɡ",
        "HH" => "h",
        "IH" => "ɪ",
        "IY" => "i",
        "JH" => "dʒ",
        "K" => "k",
        "L" => "l",
        "M" => "m",
        "N" => "n",
        "NG" => "ŋ",
        "OW" => "oʊ",
        "OY" => "ɔɪ",
        "P" => "p",
        "R" => "ɹ",
        "S" => "s",
        "SH" => "ʃ",
        "T" => "t",
        "TH" => "θ",
        "UH" => "ʊ",
        "UW" => "u",
        "V" => "v",
        "W" => "w",
        "Y" => "j",
        "Z" => "z",
        "ZH" => "ʒ",
        _ => return None,
    })
}

fn is_vowel(base: &str) -> bool {
    matches!(
        base,
        "AA" | "AE"
            | "AH"
            | "AO"
            | "AW"
            | "AY"
            | "EH"
            | "ER"
            | "EY"
            | "IH"
            | "IY"
            | "OW"
            | "OY"
            | "UH"
            | "UW"
    )
}

/// ARPAbet phones (with stress digits) -> espeak-style IPA string.
/// Primary stress `ˈ` goes at the syllable onset (after the previous
/// vowel), secondary `ˌ` likewise; unstressed AH/ER reduce to ə/ɚ.
pub fn arpabet_to_ipa(phones: &[String]) -> String {
    let mut out: Vec<String> = Vec::new();
    let mut syllable_start = 0usize;
    for phone in phones {
        let (base, stress) = match phone.chars().last() {
            Some(c @ '0'..='2') => (&phone[..phone.len() - 1], Some(c)),
            _ => (phone.as_str(), None),
        };
        if is_vowel(base) {
            match stress {
                Some('1') => out.insert(syllable_start, "ˈ".into()),
                Some('2') => out.insert(syllable_start, "ˌ".into()),
                _ => {}
            }
            let ipa = if base == "AH" && stress == Some('0') {
                "ə"
            } else {
                arpabet_ipa(base).unwrap_or("")
            };
            out.push(ipa.to_string());
            syllable_start = out.len();
        } else if let Some(ipa) = arpabet_ipa(base) {
            out.push(ipa.to_string());
        }
    }
    out.concat()
}

const ONES: [&str; 20] = [
    "zero",
    "one",
    "two",
    "three",
    "four",
    "five",
    "six",
    "seven",
    "eight",
    "nine",
    "ten",
    "eleven",
    "twelve",
    "thirteen",
    "fourteen",
    "fifteen",
    "sixteen",
    "seventeen",
    "eighteen",
    "nineteen",
];
const TENS: [&str; 10] = [
    "", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
];

fn number_words(n: u64) -> Vec<&'static str> {
    if n < 20 {
        return vec![ONES[n as usize]];
    }
    if n < 100 {
        let mut v = vec![TENS[(n / 10) as usize]];
        if n % 10 != 0 {
            v.push(ONES[(n % 10) as usize]);
        }
        return v;
    }
    if n < 1000 {
        let mut v = vec![ONES[(n / 100) as usize], "hundred"];
        if n % 100 != 0 {
            v.extend(number_words(n % 100));
        }
        return v;
    }
    if n < 1_000_000 {
        let mut v = number_words(n / 1000);
        v.push("thousand");
        if n % 1000 != 0 {
            v.extend(number_words(n % 1000));
        }
        return v;
    }
    // Very long numbers: digit by digit (phone-number style).
    n.to_string()
        .chars()
        .map(|c| ONES[c as usize - '0' as usize])
        .collect()
}

fn word_ipa(word: &str, dict: &HashMap<String, Vec<String>>) -> String {
    if let Some(phones) = dict.get(word) {
        return arpabet_to_ipa(phones);
    }
    // Suffix stripping for regular inflections missing from the dict.
    for (suffix, extra) in [
        ("ing", ""),
        ("ed", "t"),
        ("es", "ɪz"),
        ("s", "s"),
        ("ly", "li"),
        ("er", "ɚ"),
    ] {
        if let Some(stem) = word.strip_suffix(suffix) {
            if stem.len() >= 2 {
                for cand in [stem.to_string(), format!("{stem}e")] {
                    if let Some(phones) = dict.get(&cand) {
                        return format!("{}{extra}", arpabet_to_ipa(phones));
                    }
                }
            }
        }
    }
    // Last resort: spell the word letter by letter.
    word.chars()
        .filter(|c| c.is_ascii_alphabetic())
        .filter_map(|c| dict.get(&c.to_string()))
        .map(|phones| arpabet_to_ipa(phones))
        .collect::<Vec<_>>()
        .join(" ")
}

/// English text -> espeak-style IPA phoneme string (words separated
/// by spaces, sentence punctuation kept).
pub fn english_to_ipa(text: &str, dict: &HashMap<String, Vec<String>>) -> String {
    let mut out = String::new();
    let mut word = String::new();
    let mut flush = |word: &mut String, out: &mut String| {
        if word.is_empty() {
            return;
        }
        let w = word.to_lowercase();
        word.clear();
        if w.chars().all(|c| c.is_ascii_digit()) {
            if let Ok(n) = w.parse::<u64>() {
                for nw in number_words(n) {
                    out.push_str(&word_ipa(nw, dict));
                    out.push(' ');
                }
                return;
            }
        }
        out.push_str(&word_ipa(&w, dict));
        out.push(' ');
    };
    for c in text.chars() {
        if c.is_ascii_alphanumeric() || (c == '\'' && !word.is_empty()) {
            word.push(c);
        } else {
            flush(&mut word, &mut out);
            if matches!(c, '.' | ',' | '!' | '?' | ';' | ':') {
                out.push(c);
                out.push(' ');
            }
        }
    }
    flush(&mut word, &mut out);
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// IPA string -> Piper phoneme ids: BOS `^`, pad `_` between every
/// phoneme, EOS `$` (the piper phonemes_to_ids convention). Unknown
/// symbols are skipped; returns None when nothing speakable remains.
pub fn ipa_to_ids(ipa: &str, config: &PiperConfig) -> Option<Vec<i64>> {
    let bos = *config.phoneme_ids.get(&'^')?;
    let eos = *config.phoneme_ids.get(&'$')?;
    let pad = *config.phoneme_ids.get(&'_')?;
    let mut ids = vec![bos, pad];
    let mut speakable = false;
    for c in ipa.chars() {
        if let Some(id) = config.phoneme_ids.get(&c) {
            ids.push(*id);
            ids.push(pad);
            if c.is_alphabetic() {
                speakable = true;
            }
        }
    }
    if !speakable {
        return None;
    }
    ids.push(eos);
    Some(ids)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dict() -> HashMap<String, Vec<String>> {
        parse_cmudict(
            "hello HH AH0 L OW1\nworld W ER1 L D\nwelcome W EH1 L K AH0 M\n\
             to T UW1\nmy M AY1\nvideo V IH1 D IY0 OW2\nhello(2) HH EH0 L OW1\n",
        )
    }

    #[test]
    fn cmudict_first_pronunciation_wins() {
        let d = dict();
        assert_eq!(d["hello"][1], "AH0");
    }

    #[test]
    fn arpabet_stress_and_reduction() {
        assert_eq!(arpabet_to_ipa(&dict()["hello"]), "həˈloʊ");
        assert_eq!(arpabet_to_ipa(&dict()["world"]), "ˈwɚld");
        assert_eq!(arpabet_to_ipa(&dict()["welcome"]), "ˈwɛlkəm");
    }

    #[test]
    fn english_sentence_and_numbers() {
        let d = parse_cmudict(
            "hello HH AH0 L OW1\nworld W ER1 L D\ntwenty T W EH1 N T IY0\n\
             six S IH1 K S\n",
        );
        assert_eq!(english_to_ipa("Hello, world!", &d), "həˈloʊ , ˈwɚld !");
        assert!(english_to_ipa("26", &d).starts_with("ˈtwɛnti ˈsɪks"));
    }

    #[test]
    fn config_and_ids() {
        let cfg = parse_piper_config(
            r#"{"audio":{"sample_rate":22050},"inference":{"noise_scale":0.667,
            "length_scale":1,"noise_w":0.333},
            "phoneme_id_map":{"^":[1],"$":[2],"_":[0],"h":[10],"ə":[11]}}"#,
        )
        .unwrap();
        assert_eq!(cfg.sample_rate, 22050);
        assert_eq!(ipa_to_ids("hə", &cfg), Some(vec![1, 0, 10, 0, 11, 0, 2]));
        assert_eq!(ipa_to_ids("...", &cfg), None);
    }
}
