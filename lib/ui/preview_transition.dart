import '../core/models.dart';

/// Blended transition preview (v0.3.1): while the playhead is
/// inside a transition overlap, preview renders both clips and
/// blends them, mirroring the export FFmpeg `xfade`:
///
/// - fade: incoming clip opacity ramps 0 -> 1 over the overlap
///   (xfade `fade` is a crossfade);
/// - dissolve: same opacity ramp as an approximation — export
///   `dissolve` is a per-pixel random dissolve, which a realtime
///   widget stack cannot reproduce exactly;
/// - slide (`slideleft`): incoming clip translates in from the
///   right while the outgoing clip translates out to the left,
///   both at full opacity.
///
/// Timing matches export exactly: the overlap window is
/// `[clipStartTimes[i], clipStartTimes[i] + transitionDurations[i])`
/// — the same clamped durations and start times the xfade
/// `offset`/`duration` are built from. Outside an overlap this
/// returns null and preview shows the single playhead clip.
///
/// Pure function so the blend math is unit-testable without a
/// platform decoder. The outgoing clip renders from its
/// thumbnail/photo bytes (only the incoming clip owns the decoded
/// video surface), so a moving outgoing video is approximated by
/// its frame thumbnail during the blend; export remains exact.
typedef PreviewTransitionBlend = ({
  int outgoingIndex,
  int incomingIndex,
  TransitionType type,

  /// 0 at overlap start, approaching 1 at overlap end.
  double progress,

  /// Opacity for the incoming clip (fade/dissolve ramp; 1 for
  /// slide).
  double incomingOpacity,

  /// Horizontal translation of the incoming clip as a fraction
  /// of frame width (slide only; 0 otherwise).
  double incomingOffsetX,

  /// Horizontal translation of the outgoing clip as a fraction
  /// of frame width (slide only; 0 otherwise).
  double outgoingOffsetX,
});

/// Blend state at timeline [playhead] seconds, or null when the
/// playhead is not inside any transition overlap. [starts] and
/// [transitionDurations] come from the core service so preview
/// and export share the clamped overlap math.
PreviewTransitionBlend? previewTransitionBlend({
  required List<Clip> clips,
  required List<double> starts,
  required List<double> transitionDurations,
  required double playhead,
}) {
  if (!playhead.isFinite) return null;
  final count = [
    clips.length,
    starts.length,
    transitionDurations.length,
  ].reduce((a, b) => a < b ? a : b);
  for (var i = 1; i < count; i++) {
    final duration = transitionDurations[i];
    final type = clips[i].transitionIn;
    if (duration <= 0 || type == TransitionType.none) continue;
    final start = starts[i];
    if (playhead < start || playhead >= start + duration) continue;
    final progress = ((playhead - start) / duration).clamp(0.0, 1.0).toDouble();
    return (
      outgoingIndex: i - 1,
      incomingIndex: i,
      type: type,
      progress: progress,
      // slide/smooth/wipe preview as translation; circle/radial/
      // fadeBlack preview as opacity ramp (export xfade is exact).
      incomingOpacity: _isSlideLike(type) ? 1.0 : progress,
      incomingOffsetX: _isSlideLike(type) ? 1.0 - progress : 0.0,
      outgoingOffsetX: _isSlideLike(type) ? -progress : 0.0,
    );
  }
  return null;
}

bool _isSlideLike(TransitionType t) =>
    t == TransitionType.slide ||
    t == TransitionType.smooth ||
    t == TransitionType.wipe;
