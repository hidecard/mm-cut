/// Core data model for Mm Cut.
///
/// These types mirror the Rust core crate (`rust_core/`, `mm_cut_core`).
/// In stage 2 the Dart side will call the Rust implementation through
/// flutter_rust_bridge; until then [LocalCoreService] implements the same
/// logic in Dart so the editor is fully usable and testable offline.

enum AspectPreset {
  vertical('9:16', 9 / 16, 1080, 1920),
  wide('16:9', 16 / 9, 1920, 1080),
  square('1:1', 1, 1080, 1080);

  const AspectPreset(this.label, this.ratio, this.width, this.height);
  final String label;
  final double ratio;
  final int width;
  final int height;
}

/// One clip on the timeline. [sourceDuration] is the full length of the
/// source media; [trimStart]/[trimEnd] select the used window inside it.
double _cleanDuration(double value) => value.isFinite && value > 0 ? value : 0;

double _cleanTime(double value, double fallback, double max) {
  final v = value.isFinite ? value : fallback;
  return v.clamp(0, max).toDouble();
}

class Clip {
  Clip({
    required this.id,
    required this.name,
    required this.sourcePath,
    required double sourceDuration,
    double trimStart = 0,
    double? trimEnd,
  }) : sourceDuration = _cleanDuration(sourceDuration),
       trimStart = _cleanTime(trimStart, 0, _cleanDuration(sourceDuration)),
       trimEnd = _cleanTime(
         trimEnd ?? _cleanDuration(sourceDuration),
         _cleanDuration(sourceDuration),
         _cleanDuration(sourceDuration),
       ) {
    // A reversed trim window (start > end) is normalized, never kept.
    if (this.trimEnd < this.trimStart) {
      final t = this.trimStart;
      this.trimStart = this.trimEnd;
      this.trimEnd = t;
    }
  }

  final String id;
  final String name;

  /// Local file path, or a `demo://` URI for the built-in demo clips.
  final String sourcePath;
  final double sourceDuration;
  double trimStart;
  double trimEnd;

  double get duration {
    final d = trimEnd - trimStart;
    if (!d.isFinite || d <= 0) return 0;
    return d.clamp(0, _cleanDuration(sourceDuration)).toDouble();
  }

  bool get isDemo => sourcePath.startsWith('demo://');

  Clip copyWith({
    String? id,
    String? name,
    double? trimStart,
    double? trimEnd,
  }) {
    return Clip(
      id: id ?? this.id,
      name: name ?? this.name,
      sourcePath: sourcePath,
      sourceDuration: sourceDuration,
      trimStart: trimStart ?? this.trimStart,
      trimEnd: trimEnd ?? this.trimEnd,
    );
  }
}

/// One caption/subtitle cue on the project timeline (seconds).
class CaptionCue {
  CaptionCue({
    required this.id,
    required double start,
    required double end,
    required this.text,
  }) : start = start.isFinite && start > 0 ? start : 0,
       end = end.isFinite && end > 0 ? end : 0 {
    if (this.end < this.start) {
      final t = this.start;
      this.start = this.end;
      this.end = t;
    }
  }

  final String id;
  double start;
  double end;
  String text;

  bool contains(double t) => t.isFinite && t >= start && t < end;
}

class ExportSettings {
  const ExportSettings({
    this.width = 1080,
    this.height = 1920,
    this.fps = 30,
    this.videoBitrateKbps = 8000,
  });

  final int width;
  final int height;
  final int fps;
  final int videoBitrateKbps;

  /// Mm Cut never adds a watermark — that is the point of the project.
  bool get watermark => false;
}

/// An on-device AI job. Jobs never call a network API: each one needs a
/// local model file, downloaded once and then usable offline.
enum AiJobKind { autoCaption, backgroundRemove, aiVoice }

class AiJobDescriptor {
  const AiJobDescriptor({
    required this.kind,
    required this.title,
    required this.engine,
    required this.modelRequirement,
    required this.modelInstalled,
  });

  final AiJobKind kind;
  final String title;

  /// Planned local engine, e.g. `whisper.cpp / sherpa-onnx (on-device)`.
  final String engine;
  final String modelRequirement;

  /// Honest status: in v0.1 no AI model is bundled or installed yet.
  final bool modelInstalled;
}

const List<AiJobDescriptor> aiJobs = [
  AiJobDescriptor(
    kind: AiJobKind.autoCaption,
    title: 'Auto Caption',
    engine: 'Whisper / sherpa-onnx — on-device, no API',
    modelRequirement:
        'Whisper base/small model (one-time download, then offline). '
        'Burmese + English; captions stay editable after generation.',
    modelInstalled: false,
  ),
  AiJobDescriptor(
    kind: AiJobKind.backgroundRemove,
    title: 'AI Remove Background',
    engine: 'MediaPipe / ONNX matting — on-device, no API',
    modelRequirement:
        'Segmentation/matting model (one-time download, then offline). '
        'Replace background with color, image, or blur.',
    modelInstalled: false,
  ),
  AiJobDescriptor(
    kind: AiJobKind.aiVoice,
    title: 'AI Voice',
    engine: 'Offline Burmese TTS (sherpa-onnx) — on-device, no API',
    modelRequirement:
        'Burmese voice model (one-time download, then offline). '
        'Type text, generate voice-over locally.',
    modelInstalled: false,
  ),
];
