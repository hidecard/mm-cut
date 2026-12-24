//! freecoco Burmese ASR inference (only with the `ort` feature).
//! Ported from Mm Speech `engine.rs`: log-mel front-end is inside the
//! ONNX graph, input is 16 kHz mono float32, output per-frame token
//! ids (argmax inside graph; f32 logits also accepted). Audio is
//! VAD-chunked at <=10 s (M0/M2 finding: longer clips degrade).

use crate::asr::{self, Segment, VadConfig};
use crate::{segments_json, wav, AsrArgs};

pub const SAMPLE_RATE: u32 = 16_000;

pub fn run_asr(args: &AsrArgs) -> Result<usize, String> {
    let vocab_json = std::fs::read_to_string(&args.vocab)
        .map_err(|e| format!("cannot read vocab {}: {e}", args.vocab))?;
    let vocab = asr::parse_vocab(&vocab_json)?;
    let bytes =
        std::fs::read(&args.wav).map_err(|e| format!("cannot read wav {}: {e}", args.wav))?;
    let audio = wav::decode_wav(&bytes)?;
    if audio.samples.is_empty() {
        return Err("no audio samples to transcribe".into());
    }
    let samples16k;
    let samples: &[f32] = if audio.sample_rate == SAMPLE_RATE {
        &audio.samples
    } else {
        samples16k = wav::resample_linear(&audio.samples, audio.sample_rate, SAMPLE_RATE);
        &samples16k
    };

    let env = ort::init()
        .with_name("mm-cut-asr")
        .with_telemetry(false)
        .build()
        .map_err(|e| format!("ONNX Runtime init failed: {e}"))?;
    let threads = std::thread::available_parallelism()
        .map(|n| n.get().min(4))
        .unwrap_or(2);
    let load_err = |e: ort::Error| format!("cannot load ASR model {}: {e}", args.model);
    let builder = ort::session::Session::builder(&env).map_err(load_err)?;
    let builder = builder
        .with_intra_threads(threads)
        .map_err(|e| load_err(e.into()))?;
    let builder = builder
        .with_inter_threads(1)
        .map_err(|e| load_err(e.into()))?;
    let mut builder = builder;
    let mut session = builder.commit_from_file(&args.model).map_err(load_err)?;
    let input_name = session
        .inputs()
        .first()
        .map(|i| i.name().to_owned())
        .ok_or_else(|| "ASR model has no inputs".to_string())?;

    let cfg = VadConfig::default();
    let mut segments: Vec<Segment> = Vec::new();
    for (start, end) in asr::vad_chunks(samples, SAMPLE_RATE, &cfg) {
        let chunk = &samples[start..end];
        let tensor = ort::value::Tensor::from_array((
            [1usize, chunk.len()],
            chunk.to_vec().into_boxed_slice(),
        ))
        .map_err(|e| format!("tensor creation failed: {e}"))?;
        let outputs = session
            .run(ort::inputs![input_name.as_str() => tensor])
            .map_err(|e| format!("ASR inference failed: {e}"))?;
        let output = &outputs[0];
        let ids: Vec<i64> = if let Ok((_s, ids)) = output.try_extract_tensor::<i64>() {
            ids.to_vec()
        } else if let Ok((_s, ids)) = output.try_extract_tensor::<i32>() {
            ids.iter().map(|&i| i as i64).collect()
        } else if let Ok((shape, logits)) = output.try_extract_tensor::<f32>() {
            let dims: Vec<i64> = shape.iter().copied().collect();
            let vocab_n = *dims.last().unwrap_or(&0);
            if vocab_n <= 1 || logits.len() % (vocab_n as usize) != 0 {
                return Err(format!("unexpected ASR output shape {dims:?}"));
            }
            let vocab_n = vocab_n as usize;
            logits
                .chunks_exact(vocab_n)
                .map(|row| {
                    row.iter()
                        .enumerate()
                        .max_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal))
                        .map(|(i, _)| i as i64)
                        .unwrap_or(0)
                })
                .collect()
        } else {
            return Err("ASR model output is not i64/i32 ids or f32 logits".into());
        };
        let text = asr::detokenize(&asr::ctc_collapse(&ids), &vocab);
        if text.trim().is_empty() {
            continue;
        }
        let start_ms = (start as i64 * 1000) / SAMPLE_RATE as i64;
        let end_ms = (end as i64 * 1000) / SAMPLE_RATE as i64;
        let words = asr::word_timings(&ids, &vocab, start_ms, end_ms - start_ms);
        segments.push(Segment {
            start_ms,
            end_ms,
            text,
            words,
        });
    }
    std::fs::write(&args.output_json, segments_json(&segments))
        .map_err(|e| format!("cannot write {}: {e}", args.output_json))?;
    Ok(segments.len())
}
