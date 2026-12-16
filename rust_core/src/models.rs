//! On-device AI model catalog + manager state machine.
//!
//! Models are downloaded once, SHA-256-verified, cached, then run fully
//! offline. No inference API, no key, no per-use fee. See
//! `docs/ai-models.md` for choices, sizes and licenses.
//!
//! The state machine here is real and unit-tested. A catalog entry is
//! installable only when its `download_url` and `sha256` are pinned to a
//! verified source; until then install attempts are refused honestly.

use std::collections::HashMap;

use crate::ai::AiJobKind;
use crate::sha256::sha256_hex;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ModelState {
    NotInstalled,
    Downloading,
    Verifying,
    Installed,
    Failed,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ModelSpec {
    pub id: &'static str,
    pub job: AiJobKind,
    pub display_name: &'static str,
    /// File name inside the model cache: `models/<id>/<file_name>`.
    pub file_name: &'static str,
    pub approx_size_mb: u32,
    pub license: &'static str,
    /// False for e.g. Meta MMS-TTS (CC BY-NC 4.0): personal testing only;
    /// a public/commercial build must ship an Apache/MIT voice.
    pub commercial_use_allowed: bool,
    /// Pinned one-time download source; `None` until verified.
    pub download_url: Option<&'static str>,
    /// Expected SHA-256 (lowercase hex); `None` until pinned.
    pub sha256: Option<&'static str>,
    /// Exact expected size in bytes, when pinned.
    pub size_bytes: Option<u64>,
}

impl ModelSpec {
    /// A model can be installed only with a real URL *and* checksum.
    pub fn installable(&self) -> bool {
        matches!(self.download_url, Some(url) if !url.is_empty())
            && matches!(self.sha256, Some(sum) if sum.len() == 64)
    }

    /// Cache-relative path of the installed model file.
    pub fn cache_path(&self) -> String {
        format!("models/{}/{}", self.id, self.file_name)
    }
}

fn spec(
    id: &'static str,
    job: AiJobKind,
    display_name: &'static str,
    file_name: &'static str,
    approx_size_mb: u32,
    license: &'static str,
    commercial_use_allowed: bool,
) -> ModelSpec {
    ModelSpec {
        id,
        job,
        display_name,
        file_name,
        approx_size_mb,
        license,
        commercial_use_allowed,
        // Pinned only after the exact model file/host is verified;
        // see docs/ai-models.md. Null = not installable yet, honestly.
        download_url: None,
        sha256: None,
        size_bytes: None,
    }
}

/// Catalog entry with a verified download source (URL + SHA-256 + size
/// checked firsthand before pinning; see docs/ai-models.md).
#[allow(clippy::too_many_arguments)]
fn pinned_spec(
    id: &'static str,
    job: AiJobKind,
    display_name: &'static str,
    file_name: &'static str,
    approx_size_mb: u32,
    license: &'static str,
    commercial_use_allowed: bool,
    download_url: &'static str,
    sha256: &'static str,
    size_bytes: u64,
) -> ModelSpec {
    ModelSpec {
        download_url: Some(download_url),
        sha256: Some(sha256),
        size_bytes: Some(size_bytes),
        ..spec(
            id,
            job,
            display_name,
            file_name,
            approx_size_mb,
            license,
            commercial_use_allowed,
        )
    }
}

pub fn model_catalog() -> Vec<ModelSpec> {
    vec![
        // freecoco Burmese ASR (Apache-2.0, thura2 ONNX export,
        // fp16 by Mm Speech), hosted on mm-speech models-v1,
        // verified live 2026-12-16. Default Burmese caption engine:
        // M0 spike CER 1.50% real human speech vs Whisper fine-tune
        // 78%. Needs freecoco-vocab too.
        pinned_spec(
            "freecoco-asr-fp16",
            AiJobKind::AutoCaption,
            "freecoco Burmese ASR (recommended, best human speech)",
            "freecoco-asr-fp16.onnx",
            39,
            "Apache-2.0",
            true,
            "https://github.com/hidecard/mm-speech/releases/download/models-v1/freecoco-asr-fp16.onnx",
            "0c0a365e07eac0939c0a4f996fd6e9dcdbe456e48bdee13b6c213d5f9ae22e40",
            39_336_215,
        ),
        pinned_spec(
            "freecoco-vocab",
            AiJobKind::AutoCaption,
            "freecoco Burmese vocabulary (needed with ASR above)",
            "freecoco-vocab.json",
            1,
            "Apache-2.0",
            true,
            "https://github.com/hidecard/mm-speech/releases/download/models-v1/freecoco-vocab.json",
            "5154e188dec1e665f0d6411f003ba91bbdf62757f45c5188f39d018e058a4e8e",
            60_989,
        ),
        // Burmese fine-tune of OpenAI Whisper base by myandev
        // (myandev/Whisper-Base-ASR, Apache-2.0), converted to ggml
        // + q5_0 by Mm Cut, hosted on the models-v1 release.
        // Recommended/default for Burmese captions. Smoke
        // 2026-12-15: near-exact on 2.15s synthesized Burmese;
        // human speech untested. Attribution: myandev + OpenAI
        // Whisper (MIT). See docs/ai-models.md.
        pinned_spec(
            "whisper-burmese-base-q5",
            AiJobKind::AutoCaption,
            "Whisper Burmese base q5 (recommended for Burmese)",
            "ggml-burmese-base-q5_0.bin",
            55,
            "Apache-2.0 (fine-tune) / MIT (OpenAI Whisper)",
            true,
            "https://github.com/hidecard/mm-cut/releases/download/models-v1/ggml-burmese-base-q5_0.bin",
            "3ba2d84d5a512c4e391ec45cd50d07d14ffd4b48760e0ab06dd4fcdd3377319e",
            55_295_450,
        ),
        // Burmese fine-tune of OpenAI Whisper small by thantzinphyo
        // (thantzinphyo/Whisper-Small-ASR, Apache-2.0), converted
        // + q5_0 by Mm Cut, hosted on models-v1. Smoke 2026-12-15:
        // exact on 2.15s synthesized Burmese; human untested.
        pinned_spec(
            "whisper-burmese-small-q5",
            AiJobKind::AutoCaption,
            "Whisper Burmese small q5 (best Burmese quality, slower)",
            "ggml-burmese-small-q5_0.bin",
            175,
            "Apache-2.0 (fine-tune) / MIT (OpenAI Whisper)",
            true,
            "https://github.com/hidecard/mm-cut/releases/download/models-v1/ggml-burmese-small-q5_0.bin",
            "bfe666fdb038b10f9ab7203d01e7d2861b68e0fd65c726eb458260f19720bb8f",
            175_209_680,
        ),
        // Pinned 2026-12-15 from the official whisper.cpp model host and
        // verified firsthand: 147,951,465 bytes, ggml magic, SHA-256
        // below, HF repo card license MIT. See docs/ai-models.md.
        pinned_spec(
            "whisper-base",
            AiJobKind::AutoCaption,
            "Whisper base (multilingual, Burmese + English)",
            "ggml-base.bin",
            148,
            "MIT",
            true,
            "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin",
            "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe",
            147_951_465,
        ),
        // Pinned 2026-12-15 from the official whisper.cpp model host and
        // verified firsthand: 487,601,967 bytes, ggml magic, SHA-256
        // below, HF repo card license MIT. Multilingual option;
        // stock Burmese unusable in smoke — fine-tunes above are
        // the Burmese picks. See docs/ai-models.md.
        pinned_spec(
            "whisper-small",
            AiJobKind::AutoCaption,
            "Whisper small (multilingual, slower)",
            "ggml-small.bin",
            488,
            "MIT",
            true,
            "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin",
            "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b",
            487_601_967,
        ),
        // Pinned 2026-12-15 from the rembg release host and verified
        // firsthand: 4,574,861 bytes, ONNX protobuf header, SHA-256
        // below, U-2-Net Apache-2.0 / rembg MIT. See docs/ai-models.md.
        pinned_spec(
            "u2netp",
            AiJobKind::BackgroundRemove,
            "U²-Net portable matting (u2netp, ONNX)",
            "u2netp.onnx",
            5,
            "Apache-2.0 (U-2-Net) / MIT (rembg)",
            true,
            "https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx",
            "309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8",
            4_574_861,
        ),
        spec(
            "mediapipe-selfie-segmenter",
            AiJobKind::BackgroundRemove,
            "MediaPipe selfie segmenter (fast preview)",
            "selfie_segmenter.tflite",
            1,
            "Apache-2.0",
            true,
        ),
        spec(
            "modnet-matting",
            AiJobKind::BackgroundRemove,
            "MODNet portrait matting (quality export)",
            "modnet.onnx",
            13,
            "Apache-2.0",
            true,
        ),
        // Pinned 2026-12-15, verified firsthand: downloaded
        // 173,121,142 bytes, zip with encoder/decoder ONNX +
        // voice.json, SHA-256 matches upstream SHA256SUMS,
        // LICENSE Apache-2.0, NOTICE attribution required.
        pinned_spec(
            "nara-mini-shoon",
            AiJobKind::AiVoice,
            "Nara Mini v1 Burmese voice — Shoon (ONNX package)",
            "nara-mini-1-shoon.nara",
            173,
            "Apache-2.0",
            true,
            "https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-shoon.nara",
            "e31d74e809b4129d976c261105a8f9faa7c4cf772738c66f34d0e9cd0e978ce4",
            173_121_142,
        ),
        // Other three Nara voices pinned 2026-12-15, each downloaded
        // + SHA-256-verified against upstream SHA256SUMS (same
        // Apache-2.0 + NOTICE attribution as Shoon).
        pinned_spec(
            "nara-mini-thazin",
            AiJobKind::AiVoice,
            "Nara Mini v1 Burmese voice — Thazin (ONNX package)",
            "nara-mini-1-thazin.nara",
            173,
            "Apache-2.0",
            true,
            "https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-thazin.nara",
            "7a5ebd0fada86a1c603d644a1964b41602593a59d337ab2b5380fc26225854ea",
            173_128_771,
        ),
        pinned_spec(
            "nara-mini-ko-banyar",
            AiJobKind::AiVoice,
            "Nara Mini v1 Burmese voice — Ko Banyar (ONNX package)",
            "nara-mini-1-ko-banyar.nara",
            173,
            "Apache-2.0",
            true,
            "https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-ko-banyar.nara",
            "dbddc4d0f17787ac4f29806d0c0a05317bc1560acaaf23f5fd56a25e65b31f73",
            173_125_747,
        ),
        pinned_spec(
            "nara-mini-htet-myat",
            AiJobKind::AiVoice,
            "Nara Mini v1 Burmese voice — Htet Myat (ONNX package)",
            "nara-mini-1-htet-myat.nara",
            173,
            "Apache-2.0",
            true,
            "https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-htet-myat.nara",
            "e8eb76f4f08e5f5863ecb0153e7bde346e54b3eb5478c37c08ce4eb0a773a919",
            173_127_303,
        ),
        spec(
            "mms-tts-mya",
            AiJobKind::AiVoice,
            "Meta MMS-TTS Burmese (personal testing only)",
            "mms-tts-mya.onnx",
            57,
            "CC BY-NC 4.0",
            false,
        ),
    ]
}

pub fn catalog_for(job: AiJobKind) -> Vec<ModelSpec> {
    model_catalog()
        .into_iter()
        .filter(|m| m.job == job)
        .collect()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ModelError {
    UnknownModel(String),
    /// Catalog entry has no pinned URL+checksum yet.
    NotInstallable(String),
    AlreadyInstalling(String),
    ChecksumMismatch {
        expected: String,
        actual: String,
    },
    InvalidTransition {
        model: String,
        state: ModelState,
    },
}

impl std::fmt::Display for ModelError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ModelError::UnknownModel(id) => write!(f, "unknown model id: {id}"),
            ModelError::NotInstallable(id) => write!(
                f,
                "model {id} is not installable yet: download source not pinned"
            ),
            ModelError::AlreadyInstalling(id) => {
                write!(f, "model {id} is already being installed")
            }
            ModelError::ChecksumMismatch { expected, actual } => write!(
                f,
                "SHA-256 mismatch (expected {expected}, got {actual}); download discarded"
            ),
            ModelError::InvalidTransition { model, state } => {
                write!(f, "invalid transition for {model} in state {state:?}")
            }
        }
    }
}

impl std::error::Error for ModelError {}

/// Download/verify/cache state machine. The actual byte download and
/// file storage are platform concerns (Dart side today, Rust engines in
/// stage 2); this type owns the transitions and checksum verification so
/// both sides behave identically.
#[derive(Debug)]
pub struct ModelManager {
    catalog: Vec<ModelSpec>,
    states: HashMap<String, ModelState>,
    failures: HashMap<String, String>,
    progress: HashMap<String, Option<f64>>,
}

impl Default for ModelManager {
    fn default() -> Self {
        Self::new(model_catalog())
    }
}

impl ModelManager {
    pub fn new(catalog: Vec<ModelSpec>) -> Self {
        ModelManager {
            catalog,
            states: HashMap::new(),
            failures: HashMap::new(),
            progress: HashMap::new(),
        }
    }

    fn spec(&self, model_id: &str) -> Result<&ModelSpec, ModelError> {
        self.catalog
            .iter()
            .find(|m| m.id == model_id)
            .ok_or_else(|| ModelError::UnknownModel(model_id.to_string()))
    }

    pub fn catalog_for(&self, job: AiJobKind) -> Vec<ModelSpec> {
        self.catalog
            .iter()
            .filter(|m| m.job == job)
            .cloned()
            .collect()
    }

    pub fn state_of(&self, model_id: &str) -> Result<ModelState, ModelError> {
        self.spec(model_id)?;
        Ok(self
            .states
            .get(model_id)
            .copied()
            .unwrap_or(ModelState::NotInstalled))
    }

    pub fn progress_of(&self, model_id: &str) -> Result<Option<f64>, ModelError> {
        self.spec(model_id)?;
        Ok(self.progress.get(model_id).copied().flatten())
    }

    pub fn failure_of(&self, model_id: &str) -> Result<Option<&str>, ModelError> {
        self.spec(model_id)?;
        Ok(self.failures.get(model_id).map(|s| s.as_str()))
    }

    /// NotInstalled/Failed -> Downloading. Refuses unpinned catalog
    /// entries and concurrent installs. Already-installed is a no-op
    /// reported as `Installed`.
    pub fn begin_install(&mut self, model_id: &str) -> Result<ModelState, ModelError> {
        let spec = self.spec(model_id)?.clone();
        if !spec.installable() {
            return Err(ModelError::NotInstallable(model_id.to_string()));
        }
        match self.state_of(model_id)? {
            ModelState::Installed => Ok(ModelState::Installed),
            ModelState::Downloading | ModelState::Verifying => {
                Err(ModelError::AlreadyInstalling(model_id.to_string()))
            }
            ModelState::NotInstalled | ModelState::Failed => {
                self.failures.remove(model_id);
                self.progress
                    .insert(model_id.to_string(), spec.size_bytes.map(|_| 0.0));
                self.states
                    .insert(model_id.to_string(), ModelState::Downloading);
                Ok(ModelState::Downloading)
            }
        }
    }

    /// Report download progress (bytes received so far).
    pub fn report_progress(
        &mut self,
        model_id: &str,
        received_bytes: u64,
    ) -> Result<Option<f64>, ModelError> {
        let spec = self.spec(model_id)?.clone();
        if self.state_of(model_id)? != ModelState::Downloading {
            return Err(ModelError::InvalidTransition {
                model: model_id.to_string(),
                state: self.state_of(model_id)?,
            });
        }
        let progress = spec
            .size_bytes
            .filter(|total| *total > 0)
            .map(|total| (received_bytes as f64 / total as f64).clamp(0.0, 1.0));
        self.progress.insert(model_id.to_string(), progress);
        Ok(progress)
    }

    /// Downloading -> Verifying -> Installed, verifying SHA-256 of the
    /// downloaded bytes. On mismatch the state becomes Failed and the
    /// caller must discard the bytes (never cache unverified models).
    pub fn complete_install(
        &mut self,
        model_id: &str,
        downloaded_bytes: &[u8],
    ) -> Result<String, ModelError> {
        let spec = self.spec(model_id)?.clone();
        if self.state_of(model_id)? != ModelState::Downloading {
            return Err(ModelError::InvalidTransition {
                model: model_id.to_string(),
                state: self.state_of(model_id)?,
            });
        }
        self.states
            .insert(model_id.to_string(), ModelState::Verifying);
        let expected = spec.sha256.unwrap_or_default().to_lowercase();
        let actual = sha256_hex(downloaded_bytes);
        if actual != expected {
            let error = ModelError::ChecksumMismatch { expected, actual };
            self.failures
                .insert(model_id.to_string(), error.to_string());
            self.progress.insert(model_id.to_string(), None);
            self.states.insert(model_id.to_string(), ModelState::Failed);
            return Err(error);
        }
        self.progress.insert(model_id.to_string(), None);
        self.states
            .insert(model_id.to_string(), ModelState::Installed);
        Ok(spec.cache_path())
    }

    /// Any state -> Failed with a reason (e.g. network error mid-download).
    pub fn fail_install(&mut self, model_id: &str, reason: &str) -> Result<(), ModelError> {
        self.spec(model_id)?;
        self.failures
            .insert(model_id.to_string(), reason.to_string());
        self.progress.insert(model_id.to_string(), None);
        self.states.insert(model_id.to_string(), ModelState::Failed);
        Ok(())
    }

    /// Any state -> NotInstalled. Caller deletes the cached file at
    /// `spec.cache_path()`.
    pub fn remove(&mut self, model_id: &str) -> Result<String, ModelError> {
        let spec = self.spec(model_id)?.clone();
        self.failures.remove(model_id);
        self.progress.insert(model_id.to_string(), None);
        self.states
            .insert(model_id.to_string(), ModelState::NotInstalled);
        Ok(spec.cache_path())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_spec() -> ModelSpec {
        ModelSpec {
            id: "test-model",
            job: AiJobKind::AutoCaption,
            display_name: "Test model",
            file_name: "test.bin",
            approx_size_mb: 1,
            license: "MIT",
            commercial_use_allowed: true,
            download_url: Some("https://example.invalid/test.bin"),
            // SHA-256 of b"abc".
            sha256: Some("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
            size_bytes: Some(3),
        }
    }

    #[test]
    fn catalog_covers_all_jobs() {
        for job in [
            AiJobKind::AutoCaption,
            AiJobKind::BackgroundRemove,
            AiJobKind::AiVoice,
        ] {
            assert!(!catalog_for(job).is_empty());
        }
    }

    #[test]
    fn mms_is_flagged_non_commercial() {
        let mms = model_catalog()
            .into_iter()
            .find(|m| m.id == "mms-tts-mya")
            .unwrap();
        assert!(!mms.commercial_use_allowed);
    }

    #[test]
    fn whisper_base_is_pinned_and_installable() {
        // Verified firsthand 2026-12-15 (download + hash + license).
        let base = model_catalog()
            .into_iter()
            .find(|m| m.id == "whisper-base")
            .unwrap();
        assert!(base.installable());
        assert_eq!(base.size_bytes, Some(147_951_465));
        assert_eq!(
            base.sha256,
            Some("60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe")
        );
        assert!(base
            .download_url
            .unwrap()
            .starts_with("https://huggingface.co/ggerganov/whisper.cpp/"));
    }

    #[test]
    fn whisper_small_is_pinned_and_installable() {
        // Verified firsthand 2026-12-15 (download + hash + license).
        let small = model_catalog()
            .into_iter()
            .find(|m| m.id == "whisper-small")
            .unwrap();
        assert!(small.installable());
        assert_eq!(small.size_bytes, Some(487_601_967));
        assert_eq!(
            small.sha256,
            Some("1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b")
        );
    }

    #[test]
    fn burmese_whisper_fine_tunes_are_pinned() {
        for (id, size, sha) in [
            (
                "whisper-burmese-base-q5",
                55_295_450,
                "3ba2d84d5a512c4e391ec45cd50d07d14ffd4b48760e0ab06dd4fcdd3377319e",
            ),
            (
                "whisper-burmese-small-q5",
                175_209_680,
                "bfe666fdb038b10f9ab7203d01e7d2861b68e0fd65c726eb458260f19720bb8f",
            ),
        ] {
            let m = model_catalog().into_iter().find(|m| m.id == id).unwrap();
            assert!(m.installable(), "{id}");
            assert_eq!(m.size_bytes, Some(size), "{id}");
            assert_eq!(m.sha256, Some(sha), "{id}");
            assert!(m
                .download_url
                .unwrap()
                .starts_with("https://github.com/hidecard/mm-cut/releases/download/models-v1/"));
        }
        // freecoco is the first (recommended) caption model.
        assert_eq!(
            catalog_for(AiJobKind::AutoCaption)[0].id,
            "freecoco-asr-fp16"
        );
    }

    #[test]
    fn u2netp_is_pinned_and_installable() {
        // Verified firsthand 2026-12-15 (download + hash + licenses).
        let m = model_catalog()
            .into_iter()
            .find(|m| m.id == "u2netp")
            .unwrap();
        assert!(m.installable());
        assert_eq!(m.size_bytes, Some(4_574_861));
        assert_eq!(
            m.sha256,
            Some("309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8")
        );
        assert!(m
            .download_url
            .unwrap()
            .starts_with("https://github.com/danielgatis/rembg/releases/"));
    }

    #[test]
    fn unpinned_catalog_entries_are_not_installable() {
        // Everything except the pinned models stays honest.
        assert!(model_catalog()
            .iter()
            .filter(|m| {
                !matches!(
                    m.id,
                    "freecoco-asr-fp16"
                        | "freecoco-vocab"
                        | "whisper-burmese-base-q5"
                        | "whisper-burmese-small-q5"
                        | "whisper-base"
                        | "whisper-small"
                        | "u2netp"
                        | "nara-mini-shoon"
                        | "nara-mini-thazin"
                        | "nara-mini-ko-banyar"
                        | "nara-mini-htet-myat"
                )
            })
            .all(|m| !m.installable()));
        let mut manager = ModelManager::default();
        assert_eq!(
            manager.begin_install("mediapipe-selfie-segmenter"),
            Err(ModelError::NotInstallable(
                "mediapipe-selfie-segmenter".to_string(),
            ))
        );
        assert_eq!(
            manager.state_of("mediapipe-selfie-segmenter").unwrap(),
            ModelState::NotInstalled
        );
    }

    #[test]
    fn unknown_model_is_rejected() {
        let mut manager = ModelManager::default();
        assert!(matches!(
            manager.state_of("nope"),
            Err(ModelError::UnknownModel(_))
        ));
        assert!(matches!(
            manager.begin_install("nope"),
            Err(ModelError::UnknownModel(_))
        ));
        assert!(matches!(
            manager.remove("nope"),
            Err(ModelError::UnknownModel(_))
        ));
    }

    #[test]
    fn install_happy_path_with_progress_and_checksum() {
        let mut manager = ModelManager::new(vec![test_spec()]);
        assert_eq!(
            manager.begin_install("test-model").unwrap(),
            ModelState::Downloading
        );
        // Concurrent install refused.
        assert!(matches!(
            manager.begin_install("test-model"),
            Err(ModelError::AlreadyInstalling(_))
        ));
        assert_eq!(manager.report_progress("test-model", 3).unwrap(), Some(1.0));
        let path = manager.complete_install("test-model", b"abc").unwrap();
        assert_eq!(path, "models/test-model/test.bin");
        assert_eq!(
            manager.state_of("test-model").unwrap(),
            ModelState::Installed
        );
        // Re-install is a no-op; remove resets state.
        assert_eq!(
            manager.begin_install("test-model").unwrap(),
            ModelState::Installed
        );
        manager.remove("test-model").unwrap();
        assert_eq!(
            manager.state_of("test-model").unwrap(),
            ModelState::NotInstalled
        );
    }

    #[test]
    fn checksum_mismatch_fails_and_can_retry() {
        let mut manager = ModelManager::new(vec![test_spec()]);
        manager.begin_install("test-model").unwrap();
        let err = manager.complete_install("test-model", b"xyz").unwrap_err();
        assert!(matches!(err, ModelError::ChecksumMismatch { .. }));
        assert_eq!(manager.state_of("test-model").unwrap(), ModelState::Failed);
        assert!(manager.failure_of("test-model").unwrap().is_some());
        // Retry from Failed is allowed.
        assert_eq!(
            manager.begin_install("test-model").unwrap(),
            ModelState::Downloading
        );
        manager.fail_install("test-model", "network error").unwrap();
        assert_eq!(manager.state_of("test-model").unwrap(), ModelState::Failed);
        assert_eq!(
            manager.failure_of("test-model").unwrap(),
            Some("network error")
        );
    }

    #[test]
    fn complete_without_download_is_invalid() {
        let mut manager = ModelManager::new(vec![test_spec()]);
        assert!(matches!(
            manager.complete_install("test-model", b"abc"),
            Err(ModelError::InvalidTransition { .. })
        ));
    }
}
