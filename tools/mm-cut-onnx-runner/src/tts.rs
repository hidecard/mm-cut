//! Real Nara Mini TTS inference (only compiled with the `ort` feature).
//!
//! Reads a `.nara` voice package (zip: encoder.onnx, decoder.onnx,
//! voice.json, manifest.json), runs raw text through the ported Nara
//! Burmese frontend (`crate::g2p`: G2P + lexicon + number
//! verbalization + names + English), tokenizes the phoneme symbols
//! against the package vocab, runs encoder(tokens, style) ->
//! durations/prosody/text, expands frames by duration, runs
//! decoder(prosody, text, style) -> audio, and writes a real
//! 24 kHz PCM16 WAV. Input/output names are read from the graphs;
//! encoder outputs are matched by name (durations is int64,
//! prosody/text are f32), and any mismatch is an honest error,
//! never fabricated audio.
//!
//! Long text is split into <=200-char pieces like upstream
//! `synthesize.py`, synthesized piece by piece with 0.2 s of silence
//! between pieces; a piece over the 508-token context is an error.

use crate::g2p::{needs_frontend, phonemize_text, split_speech};
use crate::nara::{
    durations_i64_to_f32, expand_frames, parse_voice_json, style_for_length, tokenize_phonemes,
};
use crate::{encode_wav_pcm16, TtsArgs};
use std::io::Read;
use std::path::{Path, PathBuf};

fn extract_package(model: &str) -> Result<(PathBuf, String), String> {
    let file = std::fs::File::open(model)
        .map_err(|e| format!("cannot open voice package {model}: {e}"))?;
    let mut zip = zip::ZipArchive::new(file)
        .map_err(|e| format!("{model} is not a readable .nara zip package: {e}"))?;
    let dir = std::env::temp_dir().join(format!("mm-cut-tts-{}", std::process::id()));
    std::fs::create_dir_all(&dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
    let mut voice_json = None;
    for name in ["encoder.onnx", "decoder.onnx", "voice.json"] {
        let mut entry = zip
            .by_name(name)
            .map_err(|_| format!("voice package {model} is missing {name}"))?;
        let mut bytes = Vec::with_capacity(entry.size() as usize);
        entry
            .read_to_end(&mut bytes)
            .map_err(|e| format!("cannot read {name} from {model}: {e}"))?;
        if name == "voice.json" {
            voice_json = Some(
                String::from_utf8(bytes)
                    .map_err(|_| "voice.json is not valid UTF-8".to_string())?,
            );
        } else {
            std::fs::write(dir.join(name), &bytes)
                .map_err(|e| format!("cannot extract {name}: {e}"))?;
        }
    }
    Ok((dir, voice_json.expect("voice.json read above")))
}

fn tensor_f32(shape: Vec<usize>, data: Vec<f32>) -> Result<ort::value::Tensor<f32>, String> {
    ort::value::Tensor::from_array((shape, data.into_boxed_slice()))
        .map_err(|e| format!("tensor creation failed: {e}"))
}

/// Synthesize `args.text`; returns samples written. A `.onnx` model
/// is a Piper English voice (needs `--config` + `--dict`); anything
/// else is a Nara `.nara` Burmese package.
pub fn run_tts(args: &TtsArgs) -> Result<usize, String> {
    if args.model.ends_with(".onnx") {
        return run_piper(args);
    }
    let (dir, voice_json) = extract_package(&args.model)?;
    let result = run_tts_inner(args, &dir, &voice_json);
    let _ = std::fs::remove_dir_all(&dir);
    result
}

fn run_tts_inner(args: &TtsArgs, dir: &Path, voice_json: &str) -> Result<usize, String> {
    let meta = parse_voice_json(voice_json)?;
    if !args.voice.is_empty() && args.voice != meta.voice {
        return Err(format!(
            "voice package is '{}' but '{}' was requested; each .nara package is one voice",
            meta.voice, args.voice
        ));
    }
    let pieces: Vec<String> = if needs_frontend(&args.text) {
        split_speech(&args.text, 200)
            .into_iter()
            .map(|piece| phonemize_text(&piece))
            .collect()
    } else {
        vec![args.text.clone()]
    };
    if pieces.is_empty() || pieces.iter().all(|p| p.trim().is_empty()) {
        return Err("text produced no phonemes".into());
    }

    let env = ort::init()
        .with_name("mm-cut-tts")
        .with_telemetry(false)
        .build()
        .map_err(|e| format!("ONNX Runtime init failed: {e}"))?;
    let mut encoder = ort::session::Session::builder(&env)
        .and_then(|mut b| b.commit_from_file(dir.join("encoder.onnx")))
        .map_err(|e| format!("cannot load encoder.onnx: {e}"))?;
    let enc_inputs: Vec<String> = encoder
        .inputs()
        .iter()
        .map(|i| i.name().to_owned())
        .collect();
    if enc_inputs.len() < 2 {
        return Err(format!(
            "encoder.onnx has {} inputs, expected tokens + style",
            enc_inputs.len()
        ));
    }
    let enc_outputs: Vec<String> = encoder
        .outputs()
        .iter()
        .map(|o| o.name().to_owned())
        .collect();
    let mut decoder = ort::session::Session::builder(&env)
        .and_then(|mut b| b.commit_from_file(dir.join("decoder.onnx")))
        .map_err(|e| format!("cannot load decoder.onnx: {e}"))?;
    let dec_inputs: Vec<String> = decoder
        .inputs()
        .iter()
        .map(|i| i.name().to_owned())
        .collect();
    if dec_inputs.len() < 3 {
        return Err(format!(
            "decoder.onnx has {} inputs, expected prosody + text + style",
            dec_inputs.len()
        ));
    }

    let mut audio: Vec<f32> = Vec::new();
    for piece in &pieces {
        if piece.trim().is_empty() {
            continue;
        }
        let tokens = tokenize_phonemes(&meta, piece)?;
        if tokens.len() > 510 {
            return Err("a passage exceeds the 508-token phoneme context limit".into());
        }
        let style: Vec<f32> = style_for_length(&meta, tokens.len() - 2).to_vec();
        let token_tensor = ort::value::Tensor::from_array((
            vec![1usize, tokens.len()],
            tokens.clone().into_boxed_slice(),
        ))
        .map_err(|e| format!("tensor creation failed: {e}"))?;
        let style_tensor = tensor_f32(vec![1, 256], style.clone())?;
        let enc_out = encoder
            .run(ort::inputs![
                enc_inputs[0].as_str() => token_tensor,
                enc_inputs[1].as_str() => style_tensor
            ])
            .map_err(|e| format!("encoder inference failed: {e}"))?;

        // Match encoder outputs by name (verified graph:
        // durations tensor(int64) [1,T], prosody float [1,640,T],
        // text float [1,512,T]). Durations are int64 repeat counts,
        // NOT f32 — extracting them as f32 was the v0.1.26 bug.
        let t = tokens.len();
        let (mut durations, mut prosody, mut text_frames) = (None, None, None);
        for (i, name) in enc_outputs.iter().enumerate() {
            match name.as_str() {
                "durations" => {
                    let (shape, data) = enc_out[i]
                        .try_extract_tensor::<i64>()
                        .map_err(|e| format!("cannot read encoder durations output: {e}"))?;
                    let dims: Vec<i64> = shape.iter().copied().collect();
                    if dims != [1, t as i64] && dims != [t as i64] {
                        return Err(format!(
                            "unexpected durations shape {dims:?} for {t} tokens"
                        ));
                    }
                    durations = Some(durations_i64_to_f32(data));
                }
                "prosody" | "text" => {
                    let channels = if name == "prosody" { 640 } else { 512 };
                    let (shape, data) = enc_out[i]
                        .try_extract_tensor::<f32>()
                        .map_err(|e| format!("cannot read encoder {name} output: {e}"))?;
                    let dims: Vec<i64> = shape.iter().copied().collect();
                    if dims != [1, channels, t as i64] {
                        return Err(format!("unexpected {name} shape {dims:?} for {t} tokens"));
                    }
                    if name == "prosody" {
                        prosody = Some(data.to_vec());
                    } else {
                        text_frames = Some(data.to_vec());
                    }
                }
                _ => {
                    return Err(format!(
                        "unexpected encoder output '{name}' (expected durations/prosody/text)"
                    ))
                }
            }
        }
        let durations = durations.ok_or("encoder produced no durations output")?;
        let prosody = prosody.ok_or("encoder produced no prosody [1,640,T] output")?;
        let text_frames = text_frames.ok_or("encoder produced no text [1,512,T] output")?;
        let prosody_exp = expand_frames(&prosody, 640, &durations)?;
        let text_exp = expand_frames(&text_frames, 512, &durations)?;
        let frames = prosody_exp.len() / 640;

        let dec_out = decoder
            .run(ort::inputs![
                dec_inputs[0].as_str() => tensor_f32(vec![1, 640, frames], prosody_exp)?,
                dec_inputs[1].as_str() => tensor_f32(vec![1, 512, frames], text_exp)?,
                dec_inputs[2].as_str() => tensor_f32(vec![1, 256], style)?
            ])
            .map_err(|e| format!("decoder inference failed: {e}"))?;
        let (_shape, samples) = dec_out[0]
            .try_extract_tensor::<f32>()
            .map_err(|e| format!("cannot read decoder audio output: {e}"))?;
        if samples.is_empty() || samples.iter().any(|s| !s.is_finite()) {
            return Err("decoder produced empty or non-finite audio".into());
        }
        if !audio.is_empty() {
            audio.extend(std::iter::repeat_n(0.0f32, 4800)); // 0.2 s gap
        }
        audio.extend_from_slice(samples);
    }
    if audio.is_empty() {
        return Err("text produced no phonemes".into());
    }
    let wav = encode_wav_pcm16(&audio, meta.sample_rate);
    if let Some(parent) = Path::new(&args.output_wav).parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("cannot create {}: {e}", parent.display()))?;
        }
    }
    std::fs::write(&args.output_wav, &wav)
        .map_err(|e| format!("cannot write {}: {e}", args.output_wav))?;
    Ok(audio.len())
}

/// Piper English synthesis: CMUdict phonemization -> VITS ONNX
/// (input/input_lengths/scales -> audio), 22,050 Hz WAV out.
fn run_piper(args: &TtsArgs) -> Result<usize, String> {
    use crate::piper::{english_to_ipa, ipa_to_ids, parse_cmudict, parse_piper_config};
    let config_path = args
        .config
        .as_deref()
        .ok_or("English voice needs --config <voice.onnx.json>")?;
    let dict_path = args
        .dict
        .as_deref()
        .ok_or("English voice needs --dict <cmudict.dict>")?;
    let config = parse_piper_config(
        &std::fs::read_to_string(config_path)
            .map_err(|e| format!("cannot read piper config {config_path}: {e}"))?,
    )?;
    let dict = parse_cmudict(
        &std::fs::read_to_string(dict_path)
            .map_err(|e| format!("cannot read CMUdict {dict_path}: {e}"))?,
    );
    if dict.is_empty() {
        return Err(format!("CMUdict {dict_path} parsed empty"));
    }
    // Sentence pieces keep each VITS call short, like Piper itself.
    let mut pieces: Vec<String> = Vec::new();
    let mut cur = String::new();
    for c in args.text.chars() {
        cur.push(c);
        if matches!(c, '.' | '!' | '?') {
            pieces.push(std::mem::take(&mut cur));
        }
    }
    if !cur.trim().is_empty() {
        pieces.push(cur);
    }

    let env = ort::init()
        .with_name("mm-cut-tts")
        .with_telemetry(false)
        .build()
        .map_err(|e| format!("ONNX Runtime init failed: {e}"))?;
    let mut session = ort::session::Session::builder(&env)
        .and_then(|mut b| b.commit_from_file(&args.model))
        .map_err(|e| format!("cannot load piper model {}: {e}", args.model))?;
    let inputs: Vec<String> = session
        .inputs()
        .iter()
        .map(|i| i.name().to_owned())
        .collect();
    for need in ["input", "input_lengths", "scales"] {
        if !inputs.iter().any(|n| n == need) {
            return Err(format!(
                "piper model missing '{need}' input (has {inputs:?})"
            ));
        }
    }

    let mut audio: Vec<f32> = Vec::new();
    for piece in &pieces {
        let ipa = english_to_ipa(piece, &dict);
        let Some(ids) = ipa_to_ids(&ipa, &config) else {
            continue;
        };
        let n = ids.len();
        let ids_tensor = ort::value::Tensor::from_array((vec![1usize, n], ids.into_boxed_slice()))
            .map_err(|e| format!("tensor creation failed: {e}"))?;
        let len_tensor =
            ort::value::Tensor::from_array((vec![1usize], vec![n as i64].into_boxed_slice()))
                .map_err(|e| format!("tensor creation failed: {e}"))?;
        let scales = tensor_f32(
            vec![3],
            vec![config.noise_scale, config.length_scale, config.noise_w],
        )?;
        let out = session
            .run(ort::inputs![
                "input" => ids_tensor,
                "input_lengths" => len_tensor,
                "scales" => scales
            ])
            .map_err(|e| format!("piper inference failed: {e}"))?;
        let (_shape, samples) = out[0]
            .try_extract_tensor::<f32>()
            .map_err(|e| format!("cannot read piper audio output: {e}"))?;
        if samples.is_empty() || samples.iter().any(|s| !s.is_finite()) {
            return Err("piper produced empty or non-finite audio".into());
        }
        if !audio.is_empty() {
            audio.extend(std::iter::repeat_n(
                0.0f32,
                (config.sample_rate / 5) as usize,
            ));
        }
        audio.extend_from_slice(samples);
    }
    if audio.is_empty() {
        return Err("text produced no English phonemes".into());
    }
    let wav = encode_wav_pcm16(&audio, config.sample_rate);
    if let Some(parent) = Path::new(&args.output_wav).parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("cannot create {}: {e}", parent.display()))?;
        }
    }
    std::fs::write(&args.output_wav, &wav)
        .map_err(|e| format!("cannot write {}: {e}", args.output_wav))?;
    Ok(audio.len())
}
