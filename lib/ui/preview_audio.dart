import '../core/models.dart';

/// Multi-track preview audio (v0.3.0): music + voice tracks are
/// audible during preview, synced to the playhead, mirroring the
/// export mix as closely as a realtime player can:
///
/// - a track starts at its [AudioTrack.startOffset] (`adelay` in
///   export) and loops when [AudioTrack.loop] is on (`aloop`);
/// - volume is the track slider capped at the player's 1.0;
/// - auto-ducking approximates export's sidechaincompress /
///   caption envelope with a fixed [previewDuckFactor] gain on
///   music while a voice track is active or a caption cue is on
///   screen. Export remains the exact reference.
///
/// Pure functions so the sync math is unit-testable without a
/// platform decoder.

/// Music gain multiplier while ducked in preview. Export uses a
/// sidechain compressor (voice) / volume envelope (captions);
/// 0.25 is the audible approximation, stated in the UI.
const double previewDuckFactor = 0.25;

/// Max simultaneous preview-audio players. Extra tracks still
/// export; preview states the cap honestly instead of spawning
/// unbounded decoders.
const int previewAudioMaxTracks = 8;

/// Whether [track] should be sounding at timeline [playhead]
/// seconds. Unknown source duration = treated as long enough
/// (the player simply ends; looping unknown-length tracks wrap
/// only when the duration becomes known).
bool previewTrackActive(AudioTrack track, double playhead) {
  if (!playhead.isFinite || track.sourcePath.trim().isEmpty) return false;
  final local = playhead - track.startOffset;
  if (local < 0) return false;
  final duration = track.sourceDuration;
  if (duration == null || duration <= 0) return true;
  if (track.loop) return true;
  return local < duration;
}

/// Source-media time (seconds) for [track] at [playhead],
/// wrapping for looping tracks with a known duration.
double previewTrackSourceTime(AudioTrack track, double playhead) {
  final local = (playhead - track.startOffset).clamp(0.0, double.infinity);
  final duration = track.sourceDuration;
  if (track.loop && duration != null && duration > 0) {
    return local % duration;
  }
  if (duration != null && duration > 0) {
    return local.clamp(0.0, duration).toDouble();
  }
  return local.toDouble();
}

/// True when music should duck at [playhead]: ducking enabled
/// and (a voice track is active or a caption [duckRanges] cue
/// covers the playhead).
bool previewMusicDucked({
  required List<AudioTrack> tracks,
  required bool duckMusic,
  required List<DuckRange> duckRanges,
  required double playhead,
}) {
  if (!duckMusic) return false;
  if (tracks.any(
    (t) => t.kind == AudioTrackKind.voice && previewTrackActive(t, playhead),
  )) {
    return true;
  }
  return duckRanges.any((r) => playhead >= r.start && playhead < r.end);
}

/// Player volume (0-1) for [track] at [playhead], ducking music
/// when [ducked]. Inactive tracks get 0 (caller also pauses).
double previewTrackVolume(
  AudioTrack track, {
  required bool ducked,
  required double playhead,
}) {
  if (!previewTrackActive(track, playhead)) return 0;
  var volume = track.volume.clamp(0.0, 1.0).toDouble();
  if (ducked && track.kind == AudioTrackKind.music) {
    volume *= previewDuckFactor;
  }
  return volume;
}
