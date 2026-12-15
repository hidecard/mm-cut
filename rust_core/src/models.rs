//! On-device AI model catalog + manager state (stage 2 interface).
//!
//! Models are downloaded once, SHA-256-verified, cached, then run fully
//! offline. No inference API, no key, no per-use fee. See
//! `docs/ai-models.md` for choices, sizes and licenses.

use crate::ai::AiJobKind;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ModelState {
    NotInstalled,
    Downloading,
    Installed,
    Failed,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ModelSpec {
    pub id: &'static str,
    pub job: AiJobKind,
    pub display_name: &'static str,
    pub approx_size_mb: u32,
    pub license: &'static str,
    /// False for e.g. Meta MMS-TTS (CC BY-NC 4.0): personal testing only;
    /// a public/commercial build must ship an Apache/MIT voice.
    pub commercial_use_allowed: bool,
}

pub fn model_catalog() -> Vec<ModelSpec> {
    vec![
        ModelSpec {
            id: "whisper-base",
            job: AiJobKind::AutoCaption,
            display_name: "Whisper base (multilingual, Burmese + English)",
            approx_size_mb: 80,
            license: "MIT",
            commercial_use_allowed: true,
        },
        ModelSpec {
            id: "whisper-small",
            job: AiJobKind::AutoCaption,
            display_name: "Whisper small (better Burmese accuracy, slower)",
            approx_size_mb: 250,
            license: "MIT",
            commercial_use_allowed: true,
        },
        ModelSpec {
            id: "mediapipe-selfie-segmenter",
            job: AiJobKind::BackgroundRemove,
            display_name: "MediaPipe selfie segmenter (fast preview)",
            approx_size_mb: 1,
            license: "Apache-2.0",
            commercial_use_allowed: true,
        },
        ModelSpec {
            id: "modnet-matting",
            job: AiJobKind::BackgroundRemove,
            display_name: "MODNet portrait matting (quality export)",
            approx_size_mb: 13,
            license: "Apache-2.0",
            commercial_use_allowed: true,
        },
        ModelSpec {
            id: "burmese-tts-apache",
            job: AiJobKind::AiVoice,
            display_name: "Burmese TTS, Apache-licensed voice (sherpa-onnx)",
            approx_size_mb: 60,
            license: "Apache-2.0 (target)",
            commercial_use_allowed: true,
        },
        ModelSpec {
            id: "mms-tts-mya",
            job: AiJobKind::AiVoice,
            display_name: "Meta MMS-TTS Burmese (personal testing only)",
            approx_size_mb: 57,
            license: "CC BY-NC 4.0",
            commercial_use_allowed: false,
        },
    ]
}

pub fn catalog_for(job: AiJobKind) -> Vec<ModelSpec> {
    model_catalog()
        .into_iter()
        .filter(|m| m.job == job)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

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
}
