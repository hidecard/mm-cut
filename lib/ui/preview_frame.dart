import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/models.dart';

/// Preview rendering of one timeline frame.
///
/// Honest scope: when [videoView] is supplied it is the real
/// decoded video surface (platform decoder, synced to the
/// playhead, clip speed/volume applied); otherwise photo clips
/// show the real image file and video clips their real FFmpeg
/// thumbnail frame (placeholder otherwise). Either way this is an
/// *approximation* of the FFmpeg export: rotate/flip, filter
/// presets (colour matrix approximating the export
/// `eq`/`colorbalance`/`hue` chain), fade opacity, text overlay,
/// the caption cue at the playhead (in the selected caption style
/// preset), the zoom in/out animation preset and free keyframes
/// (scale/position/opacity interpolation) are rendered
/// live. Reverse/noise reduction cannot be played by a forward
/// decoder, so they stay badges / thumbnail fallback.
class PreviewFrame extends StatelessWidget {
  const PreviewFrame({
    super.key,
    required this.clip,
    required this.localTime,
    this.cue,
    this.imageBytes,
    this.fitMode = FitMode.pad,
    this.captionStyle = CaptionStylePreset.classic,
    this.videoView,
  });

  final Clip? clip;

  /// Seconds into [clip] on the timeline (for fade opacity).
  final double localTime;
  final CaptionCue? cue;

  /// Real image/thumbnail bytes, or null for the honest placeholder.
  final Uint8List? imageBytes;
  final FitMode fitMode;

  /// Caption style preset approximated in preview (export burn-in
  /// uses the same preset's ASS force_style).
  final CaptionStylePreset captionStyle;

  /// Decoded video surface for [clip] when playback is available
  /// and synced; null falls back to image/thumbnail/placeholder.
  final Widget? videoView;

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
                opacity:
                    previewFadeOpacity(clip, localTime) *
                    previewKeyframe(clip, localTime).opacity,
                child: ColorFiltered(
                  colorFilter: previewColorFilter(clip.filter),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final kf = previewKeyframe(clip, localTime);
                      Widget framed = Transform.translate(
                        key: const Key('preview-keyframe'),
                        offset: Offset(
                          kf.offsetX * constraints.maxWidth,
                          kf.offsetY * constraints.maxHeight,
                        ),
                        child: Transform.scale(
                          key: const Key('preview-zoom'),
                          scale: previewZoomScale(clip, localTime) * kf.scale,
                          child: _oriented(clip, _content(context, clip)),
                        ),
                      );
                      // Mask shape approx: clip preview to shape.
                      framed = switch (clip.maskShape) {
                        MaskShape.circle => ClipOval(child: framed),
                        MaskShape.rounded => ClipRRect(
                          borderRadius: BorderRadius.circular(48),
                          child: framed,
                        ),
                        MaskShape.rectangle => Padding(
                          padding: const EdgeInsets.all(24),
                          child: framed,
                        ),
                        MaskShape.none => framed,
                      };
                      return framed;
                    },
                  ),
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
            if (clip != null && clip.sticker.trim().isNotEmpty)
              Positioned(
                top: clip.stickerPosition == StickerPosition.center ? null : 12,
                bottom: clip.stickerPosition == StickerPosition.bottomRight
                    ? 56
                    : clip.stickerPosition == StickerPosition.center
                    ? 0
                    : null,
                left: clip.stickerPosition == StickerPosition.topLeft
                    ? 12
                    : clip.stickerPosition == StickerPosition.center
                    ? 0
                    : null,
                right:
                    clip.stickerPosition == StickerPosition.topRight ||
                        clip.stickerPosition == StickerPosition.bottomRight
                    ? 12
                    : clip.stickerPosition == StickerPosition.center
                    ? 0
                    : null,
                child: Center(
                  child: Text(
                    clip.sticker.trim(),
                    key: const Key('preview-sticker'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 40,
                      shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                    ),
                  ),
                ),
              ),
            if (cue != null)
              Positioned(
                left: 12,
                right: 12,
                top: switch (captionStyle.position) {
                  CaptionPosition.top => 16.0,
                  CaptionPosition.center => 0.0,
                  CaptionPosition.bottom => null,
                },
                bottom: switch (captionStyle.position) {
                  CaptionPosition.bottom => 16.0,
                  CaptionPosition.center => 0.0,
                  CaptionPosition.top => null,
                },
                child: captionStyle.position == CaptionPosition.center
                    ? Center(child: _captionBox(context))
                    : _captionBox(context),
              ),
          ],
        ),
      ),
    );
  }

  Widget _captionBox(BuildContext context) {
    // Scale caption down on narrow phones so it does not cover
    // most of the (small) preview frame.
    final scale = (MediaQuery.sizeOf(context).width / 430).clamp(0.6, 1.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
        style: TextStyle(
          color: Color(captionStyle.previewColorArgb),
          fontSize: captionStyle.previewFontSize * scale,
          fontWeight: captionStyle.previewBold
              ? FontWeight.w800
              : FontWeight.w600,
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Clip clip) {
    final video = videoView;
    if (video != null) {
      return KeyedSubtree(key: const Key('preview-video'), child: video);
    }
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
      if (clip.animation != AnimationPreset.none) clip.animation.label,
      if (clip.keyframes.isNotEmpty) 'Keyframes ${clip.keyframes.length}',
      if (clip.noiseReduction) 'Denoise',
      if (clip.chromaKey != ChromaKeyPreset.none) clip.chromaKey.label,
      if (clip.maskShape != MaskShape.none) '${clip.maskShape.label} mask',
      // Background compositing renders in export only; preview
      // cannot key/mask the decoded surface, so badge it honestly.
      if (clip.hasBackgroundComposite) 'Background (export)',
      if (clip.backgroundPath.trim().isNotEmpty && !clip.hasBackgroundComposite)
        'Background set (needs chroma/mask)',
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
    FilterPreset.sunset => _eqMatrix(
      brightness: 0.02,
      contrast: 1.08,
      saturation: 1.30,
      rGain: 1.20,
      gGain: 0.98,
      bGain: 0.80,
    ),
    FilterPreset.golden => _eqMatrix(
      brightness: 0.05,
      contrast: 1.04,
      saturation: 1.20,
      rGain: 1.14,
      gGain: 1.05,
      bGain: 0.86,
    ),
    // Vignette part of vintage/noir/dramatic has no matrix
    // equivalent; preview shows colour only, export adds vignette.
    FilterPreset.vintage => _eqMatrix(
      brightness: 0.02,
      contrast: 0.92,
      saturation: 0.72,
      rGain: 1.10,
      gGain: 1.03,
      bGain: 0.92,
    ),
    FilterPreset.forest => _eqMatrix(
      brightness: 0,
      contrast: 1.06,
      saturation: 1.18,
      rGain: 0.92,
      gGain: 1.12,
      bGain: 0.96,
    ),
    FilterPreset.pastel => _eqMatrix(
      brightness: 0.06,
      contrast: 0.88,
      saturation: 0.78,
    ),
    FilterPreset.noir => _eqMatrix(
      brightness: -0.02,
      contrast: 1.35,
      saturation: 0,
    ),
    FilterPreset.dramatic => _eqMatrix(
      brightness: -0.02,
      contrast: 1.28,
      saturation: 1.12,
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

/// Zoom scale at [localTime] into [clip], mirroring the export
/// `zoompan` ramp (1.0 <-> 1.5 linear over the clip). 1 when the
/// animation preset is none.
double previewZoomScaleFallback(Clip clip) => switch (clip.animation) {
  AnimationPreset.panLeft || AnimationPreset.panRight => 1.25,
  AnimationPreset.pulse => 1.15,
  _ => 1,
};

double previewZoomScale(Clip clip, double localTime) {
  if (clip.animation == AnimationPreset.none) return 1;
  final dur = clip.duration;
  if (!localTime.isFinite || dur <= 0) {
    return clip.animation == AnimationPreset.zoomOut
        ? 1.5
        : previewZoomScaleFallback(clip);
  }
  final t = (localTime / dur).clamp(0.0, 1.0).toDouble();
  return switch (clip.animation) {
    AnimationPreset.zoomIn => 1 + 0.5 * t,
    AnimationPreset.zoomOut => 1.5 - 0.5 * t,
    AnimationPreset.panLeft || AnimationPreset.panRight => 1.25,
    AnimationPreset.pulse => 1.15 + 0.10 * math.sin(2 * math.pi * t),
    AnimationPreset.none => 1,
  };
}

/// Interpolated free-keyframe values at [localTime], mirroring the
/// export scale/crop/opacity chain. Identity without keyframes.
({double scale, double offsetX, double offsetY, double opacity})
previewKeyframe(Clip clip, double localTime) =>
    keyframeAt(clip.keyframes, localTime.isFinite ? localTime : 0);
