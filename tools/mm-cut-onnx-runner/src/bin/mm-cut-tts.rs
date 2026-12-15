//! mm-cut-tts: Nara Burmese voice sidecar.
//! Args (from the Dart core): --model <voice.nara> --voice <id>
//! --text <text> --output <out.wav>
use mm_cut_onnx_runner::{inference_blocker, parse_tts_args};
use std::process::ExitCode;

fn main() -> ExitCode {
    let argv: Vec<String> = std::env::args().skip(1).collect();
    let parsed = match parse_tts_args(&argv) {
        Ok(p) => p,
        Err(e) => {
            eprintln!("mm-cut-tts: {e}");
            eprintln!("usage: mm-cut-tts --model <voice.nara> --voice <id> --text <text> --output <out.wav>");
            return ExitCode::from(2);
        }
    };
    if !std::path::Path::new(&parsed.model).exists() {
        eprintln!("mm-cut-tts: voice package not found: {}", parsed.model);
        return ExitCode::from(2);
    }
    if let Some(blocker) = inference_blocker() {
        eprintln!("mm-cut-tts: {blocker}");
        return ExitCode::from(3);
    }
    eprintln!("mm-cut-tts: inference wiring not verified yet");
    ExitCode::from(3)
}
