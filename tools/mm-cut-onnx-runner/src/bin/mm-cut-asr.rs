//! mm-cut-asr: freecoco Burmese ASR sidecar for Auto Caption.
//! Args: --model <freecoco-asr-fp16.onnx> --vocab <freecoco-vocab.json>
//! --wav <16k.wav> --output <segments.json>
use mm_cut_onnx_runner::{inference_blocker, parse_asr_args};
use std::process::ExitCode;

fn main() -> ExitCode {
    let argv: Vec<String> = std::env::args().skip(1).collect();
    let parsed = match parse_asr_args(&argv) {
        Ok(p) => p,
        Err(e) => {
            eprintln!("mm-cut-asr: {e}");
            eprintln!("usage: mm-cut-asr --model <model.onnx> --vocab <vocab.json> --wav <in.wav> --output <segments.json>");
            return ExitCode::from(2);
        }
    };
    for (label, path) in [
        ("model", &parsed.model),
        ("vocab", &parsed.vocab),
        ("wav", &parsed.wav),
    ] {
        if !std::path::Path::new(path).exists() {
            eprintln!("mm-cut-asr: {label} file not found: {path}");
            return ExitCode::from(2);
        }
    }
    if let Some(blocker) = inference_blocker() {
        eprintln!("mm-cut-asr: {blocker}");
        return ExitCode::from(3);
    }
    #[cfg(feature = "ort")]
    match mm_cut_onnx_runner::asr_engine::run_asr(&parsed) {
        Ok(n) => {
            println!("mm-cut-asr: wrote {} ({n} segments)", parsed.output_json);
            return ExitCode::SUCCESS;
        }
        Err(e) => {
            eprintln!("mm-cut-asr: {e}");
            return ExitCode::from(1);
        }
    }
    #[cfg(not(feature = "ort"))]
    ExitCode::from(3)
}
