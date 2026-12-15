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

/// Per-clip colour filter presets, rendered in export with FFmpeg `eq`
/// (and `hue` for mono). Preview approximates them with a colour
/// matrix; export remains the reference render.
enum FilterPreset {
  none('None'),
  vivid('Vivid'),
  warm('Warm'),
  cool('Cool'),
  mono('Mono');

  const FilterPreset(this.label);
  final String label;

  static FilterPreset fromName(String? name) => FilterPreset.values.firstWhere(
    (f) => f.name == name,
    orElse: () => FilterPreset.none,
  );
}

/// How a clip fills the export frame: letterbox pad, or crop to fill.
enum FitMode {
  pad('Fit (pad)'),
  crop('Fill (crop)');

  const FitMode(this.label);
  final String label;

  static FitMode fromName(String? name) =>
      name == 'crop' ? FitMode.crop : FitMode.pad;
}

double cleanSpeed(double v) => v.isFinite ? v.clamp(0.25, 4.0).toDouble() : 1.0;
double cleanVolume(double v) => v.isFinite ? v.clamp(0.0, 2.0).toDouble() : 1.0;
double cleanFade(double v) => v.isFinite ? v.clamp(0.0, 5.0).toDouble() : 0.0;

/// Timeline clip kind. Image clips are a still photo looped for
/// [Clip.imageDuration] seconds in export (`-loop 1`); they have no
/// audio of their own (export adds silence, music can cover it).
enum ClipKind {
  video,
  image;

  static ClipKind fromName(String? name) =>
      name == 'image' ? ClipKind.image : ClipKind.video;
}

double cleanImageDuration(double v) =>
    v.isFinite ? v.clamp(0.5, 60.0).toDouble() : 3.0;

/// Normalize a rotation to 0/90/180/270 degrees clockwise.
int cleanRotation(int v) => ((v % 360) + 360) % 360 ~/ 90 * 90;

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
    double speed = 1,
    double volume = 1,
    this.filter = FilterPreset.none,
    double fadeIn = 0,
    double fadeOut = 0,
    this.textOverlay = '',
    this.hasAudio = true,
    this.kind = ClipKind.video,
    double imageDuration = 3,
    int rotationDeg = 0,
    this.flipH = false,
    this.flipV = false,
    this.reversed = false,
  }) : speed = cleanSpeed(speed),
       imageDuration = cleanImageDuration(imageDuration),
       rotationDeg = cleanRotation(rotationDeg),
       volume = cleanVolume(volume),
       fadeIn = cleanFade(fadeIn),
       fadeOut = cleanFade(fadeOut),
       sourceDuration = _cleanDuration(sourceDuration),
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

  /// Playback speed 0.25x-4x; timeline duration = trim window / speed.
  double speed;

  /// Audio gain 0 (mute) to 2 (200%).
  double volume;
  FilterPreset filter;

  /// Video+audio fade durations in timeline seconds (0-5).
  double fadeIn;
  double fadeOut;

  /// Text burned into the export over this clip (empty = none).
  String textOverlay;

  /// Whether the source has an audio stream, from real probing
  /// (ffprobe / container handler scan) at import. Silent clips get
  /// generated silence (`anullsrc`) in export so multi-clip concat
  /// works. Defaults true when probing could not determine it —
  /// export then fails honestly in FFmpeg if the clip is silent.
  bool hasAudio;

  /// Video or still photo. Image clips ignore trim/speed/volume and
  /// play for [imageDuration] seconds.
  ClipKind kind;
  double imageDuration;

  /// Clockwise rotation in export: 0/90/180/270 (transpose filters).
  int rotationDeg;
  bool flipH;
  bool flipV;

  /// Play the trim window backwards in export (`reverse`/`areverse`).
  /// FFmpeg buffers the whole window in memory, so very long clips
  /// are heavy — the UI says so honestly.
  bool reversed;

  bool get isImage => kind == ClipKind.image;

  double get effectiveSpeed => cleanSpeed(speed);
  double get effectiveVolume => cleanVolume(volume);

  /// Trim window in source seconds, before speed.
  double get sourceWindow {
    final d = trimEnd - trimStart;
    if (!d.isFinite || d <= 0) return 0;
    return d.clamp(0, _cleanDuration(sourceDuration)).toDouble();
  }

  double get duration => isImage
      ? cleanImageDuration(imageDuration)
      : sourceWindow / effectiveSpeed;

  bool get isDemo => sourcePath.startsWith('demo://');

  Clip copyWith({
    String? id,
    String? name,
    double? trimStart,
    double? trimEnd,
    double? speed,
    double? volume,
    FilterPreset? filter,
    double? fadeIn,
    double? fadeOut,
    String? textOverlay,
    bool? hasAudio,
    ClipKind? kind,
    double? imageDuration,
    int? rotationDeg,
    bool? flipH,
    bool? flipV,
    bool? reversed,
  }) {
    return Clip(
      id: id ?? this.id,
      name: name ?? this.name,
      sourcePath: sourcePath,
      sourceDuration: sourceDuration,
      trimStart: trimStart ?? this.trimStart,
      trimEnd: trimEnd ?? this.trimEnd,
      speed: speed ?? this.speed,
      volume: volume ?? this.volume,
      filter: filter ?? this.filter,
      fadeIn: fadeIn ?? this.fadeIn,
      fadeOut: fadeOut ?? this.fadeOut,
      textOverlay: textOverlay ?? this.textOverlay,
      hasAudio: hasAudio ?? this.hasAudio,
      kind: kind ?? this.kind,
      imageDuration: imageDuration ?? this.imageDuration,
      rotationDeg: rotationDeg ?? this.rotationDeg,
      flipH: flipH ?? this.flipH,
      flipV: flipV ?? this.flipV,
      reversed: reversed ?? this.reversed,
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

/// Background music mixed under the timeline audio in export
/// (`amix`, looped to cover the timeline, trimmed to its length).
class BackgroundTrack {
  const BackgroundTrack({
    required this.name,
    required this.sourcePath,
    this.volume = 0.5,
    this.sourceDuration,
  });

  final String name;
  final String sourcePath;

  /// Mix gain 0-2 (cleaned with [cleanVolume] at export).
  final double volume;

  /// Real probed duration when known; export loops regardless.
  final double? sourceDuration;

  BackgroundTrack copyWith({double? volume}) => BackgroundTrack(
    name: name,
    sourcePath: sourcePath,
    volume: volume ?? this.volume,
    sourceDuration: sourceDuration,
  );
}

class ExportSettings {
  const ExportSettings({
    this.width = 1080,
    this.height = 1920,
    this.fps = 30,
    this.videoBitrateKbps = 8000,
    this.fitMode = FitMode.pad,
    this.burnCaptions = false,
    this.backgroundTrack,
  });

  final int width;
  final int height;
  final int fps;
  final int videoBitrateKbps;
  final FitMode fitMode;

  /// Burn caption cues into the exported video (subtitles filter).
  /// The SRT file itself is written by the export runner; the plan
  /// only references its path.
  final bool burnCaptions;

  /// Optional background music mixed under clip audio in export.
  final BackgroundTrack? backgroundTrack;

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
