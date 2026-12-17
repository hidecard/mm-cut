import 'package:flutter/material.dart';

import '../core/models.dart';

/// Decoded video playback for the editor preview, synced to the
/// timeline playhead.
///
/// Honest scope: playback uses the platform decoder through
/// `video_player` (Android / iOS / macOS) and `media_kit`/libmpv
/// (Windows / Linux, v0.2.8). Web cannot open local file paths, so
/// [open] fails there and the editor falls back to the real FFmpeg
/// thumbnail preview with the reason shown — never a faked frame. Reverse and freeze-frame clips also fall back:
/// a forward decoder cannot play them backwards/frozen, and the
/// export render remains the reference for those.
abstract class PreviewPlayerController {
  /// True after [open] succeeded for [openedPath].
  bool get isReady;

  /// Source path passed to the last successful [open], else null.
  String? get openedPath;

  /// Current decoder position (zero when not ready).
  Duration get position;

  /// Open + initialize [path]. Throws when the platform decoder is
  /// unavailable or cannot decode the file; the caller falls back
  /// to the thumbnail preview and shows the reason.
  Future<void> open(String path);

  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);

  /// Playback speed multiplier (clip speed, 0.25x-4x). Platforms
  /// may clamp internally; export remains exact.
  Future<void> setSpeed(double speed);

  /// Volume 0.0-1.0. Export gain can reach 2.0 (200%); the preview
  /// player caps at 1.0, which the UI states honestly.
  Future<void> setVolume(double volume);

  Future<void> dispose();

  /// The decoded-video surface. Only called when [isReady].
  /// [crop] mirrors the export fit mode (fill vs letterbox pad).
  Widget buildView(BuildContext context, {required bool crop});
}

typedef PreviewPlayerFactory = PreviewPlayerController Function();

/// Why [clip] cannot use decoded playback, or null when it can.
/// The string is shown in the preview status line.
String? previewPlaybackBlocker(Clip clip) {
  if (clip.isImage) return 'photo clip — still preview';
  if (clip.isDemo) return 'demo clip — import real video for playback';
  if (clip.isFrozen) return 'freeze frame — thumbnail preview';
  if (clip.reversed) return 'reversed clip — thumbnail preview';
  if (clip.sourcePath.trim().isEmpty) return 'no source file';
  return null;
}

/// Source-media time (seconds) for [localTime] timeline seconds
/// into [clip]: trim window start plus speed-scaled offset, clamped
/// inside the trim window.
double previewSourceTime(Clip clip, double localTime) {
  final t = localTime.isFinite ? localTime : 0.0;
  final source =
      clip.trimStart + t.clamp(0.0, clip.duration) * clip.effectiveSpeed;
  return source.clamp(clip.trimStart, clip.trimEnd).toDouble();
}

/// Player volume for [clip]: export gain (0-2) capped at the
/// player's 1.0 maximum.
double previewPlayerVolume(Clip clip) =>
    clip.effectiveVolume.clamp(0.0, 1.0).toDouble();

/// Whether the decoder has drifted far enough from the playhead to
/// need a corrective seek. While playing, small drift is left alone
/// (seeking every tick would stutter); while paused/scrubbing the
/// frame must sit on the playhead.
bool previewNeedsSeek({
  required double expectedSeconds,
  required double actualSeconds,
  required bool playing,
}) {
  if (!expectedSeconds.isFinite || !actualSeconds.isFinite) return false;
  final tolerance = playing ? 0.35 : 0.08;
  return (expectedSeconds - actualSeconds).abs() > tolerance;
}

/// Which decoder backs preview playback on a platform.
enum PreviewPlayerKind { videoPlayer, mediaKit }

/// Windows/Linux have no official `video_player` implementation,
/// so they use media_kit (libmpv); Android/iOS/macOS keep the
/// platform decoder. Pure so the routing is unit-testable.
PreviewPlayerKind previewPlayerKind({
  required bool isWindows,
  required bool isLinux,
}) => (isWindows || isLinux)
    ? PreviewPlayerKind.mediaKit
    : PreviewPlayerKind.videoPlayer;
