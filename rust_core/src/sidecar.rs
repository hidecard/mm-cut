//! Unified sidecar binary location — mirror of `lib/core/sidecar.dart`.
//!
//! Candidate order for every tool: user path, per-tool env override
//! (`MM_CUT_<TOOL>`), `MM_CUT_SIDECAR_DIR`, bundled `sidecars/` next
//! to the executable (legacy `ffmpeg/` for the FFmpeg family), the
//! executable directory itself, then PATH. Pure path math; existence
//! checks belong to the caller.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SidecarTool {
    Ffmpeg,
    Ffprobe,
    WhisperCli,
    MattingRunner,
    TtsRunner,
}

impl SidecarTool {
    pub fn binary_name(self) -> &'static str {
        match self {
            SidecarTool::Ffmpeg => "ffmpeg",
            SidecarTool::Ffprobe => "ffprobe",
            SidecarTool::WhisperCli => "whisper-cli",
            SidecarTool::MattingRunner => "mm-cut-matting",
            SidecarTool::TtsRunner => "mm-cut-tts",
        }
    }

    pub fn env_var(self) -> &'static str {
        match self {
            SidecarTool::Ffmpeg => "MM_CUT_FFMPEG",
            SidecarTool::Ffprobe => "MM_CUT_FFPROBE",
            SidecarTool::WhisperCli => "MM_CUT_WHISPER_CLI",
            SidecarTool::MattingRunner => "MM_CUT_MATTING_RUNNER",
            SidecarTool::TtsRunner => "MM_CUT_TTS_RUNNER",
        }
    }

    fn aliases(self) -> &'static [&'static str] {
        match self {
            SidecarTool::WhisperCli => &["whisper-cpp"],
            _ => &[],
        }
    }

    fn legacy_subdir(self) -> Option<&'static str> {
        match self {
            SidecarTool::Ffmpeg | SidecarTool::Ffprobe => Some("ffmpeg"),
            _ => None,
        }
    }
}

pub const SIDECAR_DIR_ENV_VAR: &str = "MM_CUT_SIDECAR_DIR";

/// Ordered candidate paths for `tool`. Pure path math.
#[allow(clippy::too_many_arguments)]
pub fn sidecar_candidate_paths(
    tool: SidecarTool,
    is_windows: bool,
    user_path: Option<&str>,
    env_path: Option<&str>,
    sidecar_dir: Option<&str>,
    executable_dir: Option<&str>,
    path_env: Option<&str>,
) -> Vec<String> {
    let sep = if is_windows { '\\' } else { '/' };
    let join = |dir: &str, file: &str| -> String {
        if dir.ends_with(sep) || dir.ends_with('/') {
            format!("{dir}{file}")
        } else {
            format!("{dir}{sep}{file}")
        }
    };
    let exe = |name: &str| -> String {
        if is_windows && !name.to_lowercase().ends_with(".exe") {
            format!("{name}.exe")
        } else {
            name.to_string()
        }
    };

    let mut candidates: Vec<String> = Vec::new();
    let mut add = |path: Option<&str>, candidates: &mut Vec<String>| {
        if let Some(p) = path {
            let p = p.trim();
            if !p.is_empty() && !candidates.iter().any(|c| c == p) {
                candidates.push(p.to_string());
            }
        }
    };
    let add_dir = |dir: Option<&str>, candidates: &mut Vec<String>| {
        if let Some(dir) = dir {
            let dir = dir.trim();
            if dir.is_empty() {
                return;
            }
            for name in std::iter::once(tool.binary_name()).chain(tool.aliases().iter().copied()) {
                let p = join(dir, &exe(name));
                if !candidates.contains(&p) {
                    candidates.push(p);
                }
            }
        }
    };

    add(user_path, &mut candidates);
    add(env_path, &mut candidates);
    add_dir(sidecar_dir, &mut candidates);
    if let Some(exe_dir) = executable_dir.filter(|d| !d.is_empty()) {
        add_dir(Some(&join(exe_dir, "sidecars")), &mut candidates);
        if let Some(legacy) = tool.legacy_subdir() {
            add_dir(Some(&join(exe_dir, legacy)), &mut candidates);
        }
        add_dir(Some(exe_dir), &mut candidates);
    }
    if let Some(path) = path_env {
        for dir in path.split(if is_windows { ';' } else { ':' }) {
            add_dir(Some(dir), &mut candidates);
        }
    }
    candidates
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn whisper_order_and_alias() {
        let paths = sidecar_candidate_paths(
            SidecarTool::WhisperCli,
            false,
            None,
            Some("/opt/w/whisper-cli"),
            Some("/tools"),
            Some("/app"),
            Some("/usr/bin"),
        );
        assert_eq!(
            paths,
            vec![
                "/opt/w/whisper-cli",
                "/tools/whisper-cli",
                "/tools/whisper-cpp",
                "/app/sidecars/whisper-cli",
                "/app/sidecars/whisper-cpp",
                "/app/whisper-cli",
                "/app/whisper-cpp",
                "/usr/bin/whisper-cli",
                "/usr/bin/whisper-cpp",
            ]
        );
    }

    #[test]
    fn ffmpeg_legacy_subdir_and_windows_exe() {
        let paths = sidecar_candidate_paths(
            SidecarTool::Ffmpeg,
            true,
            Some(r"C:\tools\ffmpeg.exe"),
            None,
            None,
            Some(r"C:\MmCut"),
            Some(r"C:\bin"),
        );
        assert_eq!(
            paths,
            vec![
                r"C:\tools\ffmpeg.exe",
                r"C:\MmCut\sidecars\ffmpeg.exe",
                r"C:\MmCut\ffmpeg\ffmpeg.exe",
                r"C:\MmCut\ffmpeg.exe",
                r"C:\bin\ffmpeg.exe",
            ]
        );
    }

    #[test]
    fn env_vars_are_stable() {
        assert_eq!(SidecarTool::WhisperCli.env_var(), "MM_CUT_WHISPER_CLI");
        assert_eq!(
            SidecarTool::MattingRunner.env_var(),
            "MM_CUT_MATTING_RUNNER"
        );
        assert_eq!(SidecarTool::TtsRunner.env_var(), "MM_CUT_TTS_RUNNER");
    }
}
