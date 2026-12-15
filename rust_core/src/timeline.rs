//! Timeline / project model.

#[derive(Debug, Clone, PartialEq)]
pub struct Clip {
    pub id: String,
    pub name: String,
    /// Local file path, or a `demo://` URI for built-in demo clips.
    pub source_path: String,
    pub source_duration: f64,
    pub trim_start: f64,
    pub trim_end: f64,
    /// Playback speed 0.25x-4x; timeline duration = trim window / speed.
    pub speed: f64,
    /// Audio gain 0 (mute) to 2 (200%).
    pub volume: f64,
    /// Filter preset name: none|vivid|warm|cool|mono.
    pub filter: String,
    /// Video+audio fade durations in timeline seconds (0-5).
    pub fade_in: f64,
    pub fade_out: f64,
    /// Text burned into the export over this clip (empty = none).
    pub text_overlay: String,
    /// Source has an audio stream (probed at import). Silent clips
    /// get generated silence in export so concat works.
    pub has_audio: bool,
    /// "video" or "image" (still photo looped for image_duration).
    pub kind: String,
    pub image_duration: f64,
    /// Clockwise rotation: 0/90/180/270.
    pub rotation_deg: i32,
    pub flip_h: bool,
    pub flip_v: bool,
    /// Play trim window backwards (reverse/areverse).
    pub reversed: bool,
}

pub fn clean_speed(v: f64) -> f64 {
    if v.is_finite() {
        v.clamp(0.25, 4.0)
    } else {
        1.0
    }
}
pub fn clean_volume(v: f64) -> f64 {
    if v.is_finite() {
        v.clamp(0.0, 2.0)
    } else {
        1.0
    }
}
pub fn clean_image_duration(v: f64) -> f64 {
    if v.is_finite() {
        v.clamp(0.5, 60.0)
    } else {
        3.0
    }
}

pub fn clean_rotation(v: i32) -> i32 {
    ((v % 360) + 360) % 360 / 90 * 90
}

pub fn clean_fade(v: f64) -> f64 {
    if v.is_finite() {
        v.clamp(0.0, 5.0)
    } else {
        0.0
    }
}

impl Clip {
    pub fn new(id: &str, name: &str, source_path: &str, source_duration: f64) -> Self {
        let source_duration = if source_duration.is_finite() && source_duration > 0.0 {
            source_duration
        } else {
            0.0
        };
        Self {
            id: id.to_string(),
            name: name.to_string(),
            source_path: source_path.to_string(),
            source_duration,
            trim_start: 0.0,
            trim_end: source_duration,
            speed: 1.0,
            volume: 1.0,
            filter: "none".to_string(),
            fade_in: 0.0,
            fade_out: 0.0,
            text_overlay: String::new(),
            has_audio: true,
            kind: "video".to_string(),
            image_duration: 3.0,
            rotation_deg: 0,
            flip_h: false,
            flip_v: false,
            reversed: false,
        }
    }

    pub fn effective_speed(&self) -> f64 {
        clean_speed(self.speed)
    }

    pub fn effective_volume(&self) -> f64 {
        clean_volume(self.volume)
    }

    /// Trim window in source seconds, before speed.
    pub fn source_window(&self) -> f64 {
        let d = self.trim_end - self.trim_start;
        if !d.is_finite() || d <= 0.0 {
            return 0.0;
        }
        let max = if self.source_duration.is_finite() && self.source_duration > 0.0 {
            self.source_duration
        } else {
            0.0
        };
        d.clamp(0.0, max)
    }

    pub fn is_image(&self) -> bool {
        self.kind == "image"
    }

    pub fn duration(&self) -> f64 {
        if self.is_image() {
            clean_image_duration(self.image_duration)
        } else {
            self.source_window() / self.effective_speed()
        }
    }

    pub fn is_demo(&self) -> bool {
        self.source_path.starts_with("demo://")
    }
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Project {
    pub name: String,
    pub clips: Vec<Clip>,
}

impl Project {
    pub fn total_duration(&self) -> f64 {
        self.clips.iter().map(|c| c.duration()).sum()
    }

    /// Index of the clip under timeline time `t`, if any.
    pub fn clip_index_at(&self, t: f64) -> Option<usize> {
        if !t.is_finite() || t < 0.0 {
            return None;
        }
        let mut acc = 0.0;
        for (i, clip) in self.clips.iter().enumerate() {
            let d = clip.duration();
            if d > 0.0 && t < acc + d {
                return Some(i);
            }
            acc += d;
        }
        None
    }

    /// Split the clip under `t`. Returns false when `t` is on a boundary
    /// or outside the timeline (project unchanged).
    pub fn split_at(&mut self, t: f64) -> bool {
        let Some(index) = self.clip_index_at(t) else {
            return false;
        };
        let acc: f64 = self.clips[..index].iter().map(|c| c.duration()).sum();
        let offset = t - acc;
        let clip = self.clips[index].clone();
        if offset <= 0.01 || offset >= clip.duration() - 0.01 {
            return false;
        }
        let mut left = clip.clone();
        let mut right = clip.clone();
        if clip.is_image() {
            left.image_duration = offset;
            right.image_duration = clip.duration() - offset;
        } else {
            let cut = clip.trim_start + offset * clip.effective_speed();
            left.trim_end = cut;
            right.trim_start = cut;
        }
        // Unique id even when splitting the left half of an earlier split.
        let mut new_id = format!("{}-b", right.id);
        let mut n = 2;
        while self.clips.iter().any(|c| c.id == new_id) {
            new_id = format!("{}-b{n}", right.id);
            n += 1;
        }
        right.id = new_id;
        if !right.name.ends_with("(2)") {
            right.name = format!("{} (2)", right.name);
        }
        self.clips.splice(index..=index, [left, right]);
        true
    }

    pub fn remove_clip(&mut self, index: usize) -> bool {
        if index >= self.clips.len() || self.clips.len() <= 1 {
            return false;
        }
        self.clips.remove(index);
        true
    }

    pub fn move_clip(&mut self, from: usize, to: usize) -> bool {
        if from >= self.clips.len() || to >= self.clips.len() || from == to {
            return false;
        }
        let clip = self.clips.remove(from);
        self.clips.insert(to, clip);
        true
    }
}

/// Clamp a trim window so start < end and both stay inside the source.
pub fn clamp_trim(clip: &Clip, start: f64, end: f64) -> (f64, f64) {
    let max = if clip.source_duration.is_finite() && clip.source_duration > 0.0 {
        clip.source_duration
    } else {
        0.0
    };
    if max == 0.0 {
        return (0.0, 0.0);
    }
    let mut s = if start.is_finite() { start } else { 0.0 }.clamp(0.0, max);
    let mut e = if end.is_finite() { end } else { max }.clamp(0.0, max);
    if e - s < 0.1 {
        e = (s + 0.1 + 1e-9).clamp(0.0, max);
        if e - s < 0.1 {
            s = (e - 0.1 - 1e-9).clamp(0.0, max);
        }
    }
    (s, e)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn demo() -> Project {
        let mut b = Clip::new("b", "B", "demo://b", 20.0);
        b.trim_start = 5.0;
        b.trim_end = 15.0;
        Project {
            name: "demo".into(),
            clips: vec![Clip::new("a", "A", "demo://a", 10.0), b],
        }
    }

    #[test]
    fn total_duration_sums_trimmed_clips() {
        assert_eq!(demo().total_duration(), 20.0);
    }

    #[test]
    fn clip_index_at_finds_clip() {
        let p = demo();
        assert_eq!(p.clip_index_at(0.0), Some(0));
        assert_eq!(p.clip_index_at(10.0), Some(1));
        assert_eq!(p.clip_index_at(25.0), None);
    }

    #[test]
    fn split_inside_clip_keeps_total() {
        let mut p = demo();
        assert!(p.split_at(4.0));
        assert_eq!(p.clips.len(), 3);
        assert_eq!(p.clips[0].duration(), 4.0);
        assert_eq!(p.clips[1].duration(), 6.0);
        assert_eq!(p.total_duration(), 20.0);
    }

    #[test]
    fn split_respects_trim_offset() {
        let mut p = demo();
        assert!(p.split_at(14.0));
        assert_eq!(p.clips[1].trim_end, 9.0);
        assert_eq!(p.clips[2].trim_start, 9.0);
    }

    #[test]
    fn split_on_boundary_is_noop() {
        let mut p = demo();
        assert!(!p.split_at(10.0));
        assert!(!p.split_at(0.0));
        assert_eq!(p.clips.len(), 2);
    }

    #[test]
    fn clamp_trim_keeps_valid_window() {
        let clip = Clip::new("a", "A", "demo://a", 10.0);
        let (s, e) = clamp_trim(&clip, 8.0, 8.0);
        assert!(e - s >= 0.1);
        assert_eq!(clamp_trim(&clip, -5.0, 99.0), (0.0, 10.0));
    }

    #[test]
    fn clip_index_at_rejects_negative_and_nan() {
        let p = demo();
        assert_eq!(p.clip_index_at(-1.0), None);
        assert_eq!(p.clip_index_at(f64::NAN), None);
        assert_eq!(p.clip_index_at(20.0), None);
    }

    #[test]
    fn repeated_split_ids_stay_unique() {
        let mut p = demo();
        assert!(p.split_at(4.0)); // a, a-b, b
        assert!(p.split_at(2.0)); // split left half again: a, a-b2, a-b, b
        let ids: Vec<&str> = p.clips.iter().map(|c| c.id.as_str()).collect();
        let mut unique = ids.clone();
        unique.sort_unstable();
        unique.dedup();
        assert_eq!(ids.len(), unique.len(), "duplicate ids: {ids:?}");
        assert_eq!(p.total_duration(), 20.0);
    }

    #[test]
    fn speed_scales_duration_and_split() {
        let mut c = Clip::new("a", "A", "demo://a", 10.0);
        c.speed = 2.0;
        assert_eq!(c.duration(), 5.0);
        c.speed = 99.0;
        assert_eq!(c.effective_speed(), 4.0);
        c.speed = 2.0;
        let mut p = Project {
            name: "x".into(),
            clips: vec![c],
        };
        assert!(p.split_at(2.5));
        assert_eq!(p.clips[0].trim_end, 5.0);
        assert_eq!(p.total_duration(), 5.0);
    }

    #[test]
    fn image_clip_duration_and_split() {
        let mut c = Clip::new("p", "Photo", "/tmp/p.png", 0.0);
        c.kind = "image".into();
        c.image_duration = 4.0;
        c.has_audio = false;
        assert_eq!(c.duration(), 4.0);
        let mut p = Project {
            name: "x".into(),
            clips: vec![c],
        };
        assert!(p.split_at(1.5));
        assert_eq!(p.clips[0].duration(), 1.5);
        assert_eq!(p.clips[1].duration(), 2.5);
        assert_eq!(clean_rotation(450), 90);
        assert_eq!(clean_rotation(-90), 270);
    }

    #[test]
    fn remove_and_move() {
        let mut p = demo();
        assert!(p.move_clip(0, 1));
        assert_eq!(p.clips[0].id, "b");
        assert!(p.remove_clip(0));
        assert!(!p.remove_clip(0)); // keep at least one
    }
}
