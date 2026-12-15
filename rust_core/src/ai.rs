//! On-device AI job descriptors.
//!
//! Every job runs locally with a downloaded-once model file. No network
//! API, no API key, no per-use fee, no upload. In v0.1 no model is
//! bundled or installed yet — `model_installed` says so honestly and the
//! UI shows that status instead of faking a result.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AiJobKind {
    AutoCaption,
    BackgroundRemove,
    AiVoice,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AiJobDescriptor {
    pub kind: AiJobKind,
    pub title: &'static str,
    pub engine: &'static str,
    pub model_requirement: &'static str,
    pub model_installed: bool,
}

pub fn ai_jobs() -> Vec<AiJobDescriptor> {
    vec![
        AiJobDescriptor {
            kind: AiJobKind::AutoCaption,
            title: "Auto Caption",
            engine: "Whisper / sherpa-onnx — on-device, no API",
            model_requirement: "Whisper base/small model (one-time download, then offline). \
                Burmese + English; captions stay editable after generation.",
            model_installed: false,
        },
        AiJobDescriptor {
            kind: AiJobKind::BackgroundRemove,
            title: "AI Remove Background",
            engine: "MediaPipe / ONNX matting — on-device, no API",
            model_requirement: "Segmentation/matting model (one-time download, then offline). \
                Replace background with color, image, or blur.",
            model_installed: false,
        },
        AiJobDescriptor {
            kind: AiJobKind::AiVoice,
            title: "AI Voice",
            engine: "Offline Burmese TTS (sherpa-onnx) — on-device, no API",
            model_requirement: "Burmese voice model (one-time download, then offline). \
                Type text, generate voice-over locally.",
            model_installed: false,
        },
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn three_jobs_none_installed_in_v01() {
        let jobs = ai_jobs();
        assert_eq!(jobs.len(), 3);
        assert!(jobs.iter().all(|j| !j.model_installed));
    }
}
