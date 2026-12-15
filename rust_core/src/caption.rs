//! Caption cues and SRT generation.

#[derive(Debug, Clone, PartialEq)]
pub struct CaptionCue {
    pub id: String,
    pub start: f64,
    pub end: f64,
    pub text: String,
}

impl CaptionCue {
    pub fn contains(&self, t: f64) -> bool {
        t.is_finite() && t >= self.start && t < self.end
    }
}

fn srt_time(seconds: f64) -> String {
    let clean = if seconds.is_finite() && seconds > 0.0 {
        seconds
    } else {
        0.0
    };
    let ms = (clean * 1000.0).round() as i64;
    let h = ms / 3_600_000;
    let m = (ms % 3_600_000) / 60_000;
    let s = (ms % 60_000) / 1_000;
    let milli = ms % 1_000;
    format!("{h:02}:{m:02}:{s:02},{milli:03}")
}

/// Render cues as an SRT document, sorted by start time.
/// Empty cues are dropped, times are clamped to >= 0 with end > start, and
/// blank lines inside text are collapsed (a blank line would terminate the
/// SRT cue early and corrupt every following cue).
pub fn captions_to_srt(cues: &[CaptionCue]) -> String {
    let mut normalized: Vec<(f64, f64, String)> = cues
        .iter()
        .filter(|c| !c.text.trim().is_empty())
        .map(|c| {
            let start = if c.start.is_finite() && c.start > 0.0 {
                c.start
            } else {
                0.0
            };
            let end = if c.end.is_finite() && c.end > start {
                c.end
            } else {
                start + 0.5
            };
            let mut text = c.text.replace("\r\n", "\n").replace('\r', "\n");
            text = text.trim().to_string();
            while text.contains("\n\n") {
                text = text.replace("\n\n", "\n");
            }
            // Lines that are only whitespace also act as blank lines.
            let text = text
                .lines()
                .map(|l| l.trim_end())
                .filter(|l| !l.trim().is_empty())
                .collect::<Vec<_>>()
                .join("\n");
            (start, end, text)
        })
        .collect();
    normalized.sort_by(|a, b| {
        a.0.partial_cmp(&b.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then(a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal))
    });
    let mut out = String::new();
    for (i, (start, end, text)) in normalized.iter().enumerate() {
        out.push_str(&format!(
            "{}\n{} --> {}\n{}\n\n",
            i + 1,
            srt_time(*start),
            srt_time(*end),
            text
        ));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn srt_formats_sorted_cues() {
        let cues = vec![
            CaptionCue {
                id: "2".into(),
                start: 3.0,
                end: 4.5,
                text: "Second".into(),
            },
            CaptionCue {
                id: "1".into(),
                start: 0.0,
                end: 2.0,
                text: "First".into(),
            },
        ];
        let srt = captions_to_srt(&cues);
        assert!(srt.contains("1\n00:00:00,000 --> 00:00:02,000\nFirst"));
        assert!(srt.contains("2\n00:00:03,000 --> 00:00:04,500\nSecond"));
    }

    #[test]
    fn srt_normalizes_invalid_cues() {
        let cues = vec![
            CaptionCue {
                id: "e".into(),
                start: 0.0,
                end: 1.0,
                text: "  ".into(),
            },
            CaptionCue {
                id: "n".into(),
                start: -2.0,
                end: -1.0,
                text: "Neg\n\n\nlines".into(),
            },
            CaptionCue {
                id: "z".into(),
                start: 5.0,
                end: 5.0,
                text: "Zero".into(),
            },
        ];
        let srt = captions_to_srt(&cues);
        assert!(
            srt.contains("1\n00:00:00,000 --> 00:00:00,500\nNeg\nlines"),
            "{srt}"
        );
        assert!(
            srt.contains("2\n00:00:05,000 --> 00:00:05,500\nZero"),
            "{srt}"
        );
    }

    #[test]
    fn cue_contains() {
        let cue = CaptionCue {
            id: "1".into(),
            start: 1.0,
            end: 2.0,
            text: "x".into(),
        };
        assert!(cue.contains(1.5));
        assert!(!cue.contains(2.0));
    }
}
