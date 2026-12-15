import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/models.dart';

/// Preview rendering of one timeline frame.
///
/// Honest scope: this is an *approximation* of the FFmpeg export, not
/// a decoded video frame. Photo clips show the real image file;
/// video clips show their real FFmpeg thumbnail frame when available
/// (placeholder otherwise). Rotate/flip, filter presets (colour
/// matrix approximating the export `eq`/`colorbalance`/`hue` chain),
/// fade opacity, text overlay and the caption cue at the playhead
/// are rendered live. Speed/volume/reverse cannot be heard/seen in a
/// still preview, so they are shown as badges instead of faked.
class PreviewFrame extends StatelessWidget {
  const PreviewFrame({
    super.key,
    required this.clip,
    required this.localTime,
    this.cue,
    this.imageBytes,
    this.fitMode = FitMode.pad,
  });

  final Clip? clip;

  /// Seconds into [clip] on the timeline (for fade opacity).
  final double localTime;
  final CaptionCue? cue;

  /// Real image/thumbnail bytes, or null for the honest placeholder.
  final Uint8List? imageBytes;
  final FitMode fitMode;

  @override
  Widget build(BuildContext context) {
    final clip = this.clip;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (clip != null)
              Opacity(
                opacity: previewFadeOpacity(clip, localTime),
                child: ColorFiltered(
                  colorFilter: previewColorFilter(clip.filter),
                  child: _oriented(clip, _content(context, clip)),
                ),
              )
            else
              const Center(
                child: Text('No clip', style: TextStyle(color: Colors.white)),
              ),
            if (clip != null) _badges(clip),
            if (clip != null && clip.textOverlay.trim().isNotEmpty)
              Positioned(
                left: 12,
                right: 12,
                top: 28,
                child: Text(
                  clip.textOverlay.trim(),
                  key: const Key('preview-text-overlay'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    shadows: [
                      Shadow(color: Colors.black, blurRadius: 4),
                      Shadow(color: Colors.black, offset: Offset(1, 1)),
                    ],
                  ),
                ),
              ),
            if (cue != null)
              Positioned(
                left: 12,
                right: 12,
                bottom: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    cue!.text,
                    key: const Key('preview-caption'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Clip clip) {
    final bytes = imageBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        key: const Key('preview-image'),
        fit: fitMode == FitMode.crop ? BoxFit.cover : BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _placeholder(context, clip),
      );
    }
    return _placeholder(context, clip);
  }

  Widget _placeholder(BuildContext context, Clip clip) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primaryContainer, scheme.tertiaryContainer],
        ),
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  clip.isImage ? Icons.photo_outlined : Icons.movie_outlined,
                  size: 56,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(height: 8),
                Text(
                  clip.name,
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                Text(
                  clip.isDemo
                      ? 'Demo clip — use Import to add real video'
                      : clip.sourcePath,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Rotate (quarter turns, clockwise like export transpose) + flip.
  Widget _oriented(Clip clip, Widget child) {
    Widget result = child;
    if (clip.flipH || clip.flipV) {
      result = Transform(
        key: const Key('preview-flip'),
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(
          clip.flipH ? -1 : 1,
          clip.flipV ? -1 : 1,
          1,
        ),
        child: result,
      );
    }
    final turns = (clip.rotationDeg ~/ 90) % 4;
    if (turns != 0) {
      result = RotatedBox(
        key: const Key('preview-rotate'),
        quarterTurns: turns,
        child: result,
      );
    }
    return result;
  }

  Widget _badges(Clip clip) {
    final badges = <String>[
      if (clip.filter != FilterPreset.none) clip.filter.label,
      if (!clip.isImage && clip.effectiveSpeed != 1)
        '${_trimNum(clip.effectiveSpeed)}x speed',
      if (!clip.isImage && clip.effectiveVolume != 1)
        clip.effectiveVolume == 0
            ? 'Muted'
            : 'Vol ${(_trimNum(clip.effectiveVolume * 100))}%',
      if (clip.reversed) 'Reversed',
      if (clip.rotationDeg != 0) '${clip.rotationDeg}°',
      if (clip.flipH) 'Flip H',
      if (clip.flipV) 'Flip V',
    ];
    if (badges.isEmpty) return const SizedBox.shrink();
    return Positioned(
      left: 8,
      top: 8,
      child: Wrap(
        spacing: 4,
        children: [
          for (final b in badges)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                b,
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}

String _trimNum(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

/// Fade opacity at [localTime] into [clip], mirroring export: fades
/// are clamped to half the clip duration and ramp linearly (export
/// fades to black; preview fades over the black frame background,
/// which reads the same).
double previewFadeOpacity(Clip clip, double localTime) {
  final dur = clip.duration;
  if (!localTime.isFinite || dur <= 0) return 1;
  final fadeIn = math.min(cleanFade(clip.fadeIn), dur / 2);
  final fadeOut = math.min(cleanFade(clip.fadeOut), dur / 2);
  var opacity = 1.0;
  if (fadeIn > 0 && localTime < fadeIn) {
    opacity = math.min(opacity, (localTime / fadeIn).clamp(0.0, 1.0));
  }
  final remaining = dur - localTime;
  if (fadeOut > 0 && remaining < fadeOut) {
    opacity = math.min(opacity, (remaining / fadeOut).clamp(0.0, 1.0));
  }
  return opacity.clamp(0.0, 1.0).toDouble();
}

/// Colour matrix approximating each export filter preset
/// (`eq` brightness/contrast/saturation + `colorbalance`/`hue`).
/// Approximation only — export remains the reference render.
ColorFilter previewColorFilter(FilterPreset preset) {
  return switch (preset) {
    FilterPreset.none => const ColorFilter.mode(
      Colors.transparent,
      BlendMode.dst,
    ),
    // eq=brightness=0.02:contrast=1.12:saturation=1.35
    FilterPreset.vivid => _eqMatrix(
      brightness: 0.02,
      contrast: 1.12,
      saturation: 1.35,
    ),
    // eq=brightness=0.03:contrast=1.05:saturation=1.15,
    // colorbalance=rs=0.12:gs=0.02:bs=-0.12
    FilterPreset.warm => _eqMatrix(
      brightness: 0.03,
      contrast: 1.05,
      saturation: 1.15,
      rGain: 1.12,
      gGain: 1.02,
      bGain: 0.88,
    ),
    // eq=contrast=1.05:saturation=1.08,
    // colorbalance=rs=-0.10:gs=0.0:bs=0.14
    FilterPreset.cool => _eqMatrix(
      brightness: 0,
      contrast: 1.05,
      saturation: 1.08,
      rGain: 0.90,
      bGain: 1.14,
    ),
    // hue=s=0,eq=contrast=1.10:brightness=0.01
    FilterPreset.mono => _eqMatrix(
      brightness: 0.01,
      contrast: 1.10,
      saturation: 0,
    ),
  };
}

ColorFilter _eqMatrix({
  required double brightness,
  required double contrast,
  required double saturation,
  double rGain = 1,
  double gGain = 1,
  double bGain = 1,
}) {
  // Saturation matrix (Rec. 709 luma), then contrast about mid-grey,
  // brightness offset and per-channel gain, in 0-255 space.
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final s = saturation;
  final inv = 1 - s;
  final offset = (brightness + (1 - contrast) / 2) * 255;
  List<double> row(double gain, double r, double g, double b) => [
    gain * contrast * r,
    gain * contrast * g,
    gain * contrast * b,
    0,
    gain * offset,
  ];
  return ColorFilter.matrix([
    ...row(rGain, inv * lr + s, inv * lg, inv * lb),
    ...row(gGain, inv * lr, inv * lg + s, inv * lb),
    ...row(bGain, inv * lr, inv * lg, inv * lb + s),
    0,
    0,
    0,
    1,
    0,
  ]);
}
