//! mm-cut-matting: u2netp background-removal sidecar.
//! Args (from the Dart core): --model <onnx> --input <dir> --output <dir>
use mm_cut_onnx_runner::{inference_blocker, parse_matting_args};
use std::process::ExitCode;

fn main() -> ExitCode {
    let argv: Vec<String> = std::env::args().skip(1).collect();
    let parsed = match parse_matting_args(&argv) {
        Ok(p) => p,
        Err(e) => {
            eprintln!("mm-cut-matting: {e}");
            eprintln!("usage: mm-cut-matting --model <u2netp.onnx> --input <framesDir> --output <matteDir>");
            return ExitCode::from(2);
        }
    };
    if !std::path::Path::new(&parsed.model).exists() {
        eprintln!("mm-cut-matting: model not found: {}", parsed.model);
        return ExitCode::from(2);
    }
    if let Some(blocker) = inference_blocker() {
        eprintln!("mm-cut-matting: {blocker}");
        return ExitCode::from(3);
    }
    #[cfg(feature = "ort")]
    {
        match mm_cut_onnx_runner::matting::run_matting(&parsed) {
            Ok(n) => {
                println!(
                    "mm-cut-matting: wrote {n} matte(s) to {}",
                    parsed.output_dir
                );
                ExitCode::SUCCESS
            }
            Err(e) => {
                eprintln!("mm-cut-matting: {e}");
                ExitCode::from(1)
            }
        }
    }
    #[cfg(not(feature = "ort"))]
    {
        unreachable!("blocker above covers non-ort builds")
    }
}
