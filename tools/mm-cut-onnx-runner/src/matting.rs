//! Real u2netp inference (only compiled with the `ort` feature).
//!
//! Reads PNG frames from the input directory, runs each through the
//! pinned u2netp ONNX model, and writes same-named grayscale alpha
//! matte PNGs to the output directory — exactly the shape the Dart
//! core's FFmpeg composite plans consume (`alphamerge`).

use crate::{
    mask_to_bytes, resize_gray_bilinear, resize_rgb_bilinear, u2net_normalize_chw, MattingArgs,
    U2NETP_INPUT,
};
use std::path::{Path, PathBuf};

fn decode_png_rgb(path: &Path) -> Result<(Vec<u8>, usize, usize), String> {
    let file =
        std::fs::File::open(path).map_err(|e| format!("cannot open {}: {e}", path.display()))?;
    let mut decoder = png::Decoder::new(std::io::BufReader::new(file));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder
        .read_info()
        .map_err(|e| format!("{}: {e}", path.display()))?;
    let mut buf = vec![
        0u8;
        reader
            .output_buffer_size()
            .ok_or_else(|| format!("{}: unknown PNG output size", path.display()))?
    ];
    let info = reader
        .next_frame(&mut buf)
        .map_err(|e| format!("{}: {e}", path.display()))?;
    buf.truncate(info.buffer_size());
    let (w, h) = (info.width as usize, info.height as usize);
    let rgb = match info.color_type {
        png::ColorType::Rgb => buf,
        png::ColorType::Rgba => buf
            .chunks_exact(4)
            .flat_map(|p| [p[0], p[1], p[2]])
            .collect(),
        png::ColorType::Grayscale => buf.iter().flat_map(|&g| [g, g, g]).collect(),
        png::ColorType::GrayscaleAlpha => buf
            .chunks_exact(2)
            .flat_map(|p| [p[0], p[0], p[0]])
            .collect(),
        other => {
            return Err(format!(
                "{}: unsupported PNG color type {other:?}",
                path.display()
            ))
        }
    };
    if rgb.len() != w * h * 3 {
        return Err(format!("{}: decoded size mismatch", path.display()));
    }
    Ok((rgb, w, h))
}

fn encode_png_gray(path: &Path, gray: &[u8], w: usize, h: usize) -> Result<(), String> {
    let file = std::fs::File::create(path)
        .map_err(|e| format!("cannot create {}: {e}", path.display()))?;
    let mut encoder = png::Encoder::new(std::io::BufWriter::new(file), w as u32, h as u32);
    encoder.set_color(png::ColorType::Grayscale);
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder
        .write_header()
        .map_err(|e| format!("{}: {e}", path.display()))?;
    writer
        .write_image_data(gray)
        .map_err(|e| format!("{}: {e}", path.display()))?;
    writer
        .finish()
        .map_err(|e| format!("{}: {e}", path.display()))
}

/// Run matting over every PNG frame in `args.input_dir`; returns the
/// number of mattes written. Errors are plain strings for the CLI.
pub fn run_matting(args: &MattingArgs) -> Result<usize, String> {
    let input_dir = Path::new(&args.input_dir);
    let mut frames: Vec<PathBuf> = std::fs::read_dir(input_dir)
        .map_err(|e| format!("cannot read input dir {}: {e}", args.input_dir))?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| {
            p.extension()
                .and_then(|x| x.to_str())
                .is_some_and(|x| x.eq_ignore_ascii_case("png"))
        })
        .collect();
    frames.sort();
    if frames.is_empty() {
        return Err(format!("no PNG frames in {}", args.input_dir));
    }
    std::fs::create_dir_all(&args.output_dir)
        .map_err(|e| format!("cannot create output dir {}: {e}", args.output_dir))?;

    let env = ort::init()
        .with_name("mm-cut-matting")
        .with_telemetry(false)
        .build()
        .map_err(|e| format!("ONNX Runtime init failed: {e}"))?;
    // ort 2.0.0-rc.15 API (pinned exactly in Cargo.toml):
    // Session::builder takes &Environment from ort::init().
    let mut session = ort::session::Session::builder(&env)
        .and_then(|mut b| b.commit_from_file(&args.model))
        .map_err(|e| format!("cannot load model {}: {e}", args.model))?;
    // Use the model's own first input name instead of assuming one.
    let input_name = session
        .inputs()
        .first()
        .map(|i| i.name().to_owned())
        .ok_or_else(|| format!("model {} has no inputs", args.model))?;

    let mut written = 0usize;
    for frame in &frames {
        let (rgb, w, h) = decode_png_rgb(frame)?;
        let small = resize_rgb_bilinear(&rgb, w, h, U2NETP_INPUT, U2NETP_INPUT)?;
        let chw = u2net_normalize_chw(&small, U2NETP_INPUT, U2NETP_INPUT)?;
        let tensor = ort::value::Tensor::from_array((
            [1usize, 3, U2NETP_INPUT, U2NETP_INPUT],
            chw.into_boxed_slice(),
        ))
        .map_err(|e| format!("tensor creation failed: {e}"))?;
        let outputs = session
            .run(ort::inputs![input_name.as_str() => tensor])
            .map_err(|e| format!("inference failed on {}: {e}", frame.display()))?;
        // u2netp emits 7 side outputs; the first is the fused mask.
        let (shape, mask) = outputs[0]
            .try_extract_tensor::<f32>()
            .map_err(|e| format!("cannot read mask output: {e}"))?;
        if mask.len() != U2NETP_INPUT * U2NETP_INPUT {
            return Err(format!(
                "unexpected mask shape {shape:?} ({} values)",
                mask.len()
            ));
        }
        let matte320 = mask_to_bytes(mask);
        let matte = resize_gray_bilinear(&matte320, U2NETP_INPUT, U2NETP_INPUT, w, h)?;
        let name = frame
            .file_name()
            .ok_or_else(|| format!("bad frame path {}", frame.display()))?;
        encode_png_gray(&Path::new(&args.output_dir).join(name), &matte, w, h)?;
        written += 1;
    }
    Ok(written)
}
