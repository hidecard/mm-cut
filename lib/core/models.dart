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

/// One-tap export presets (CapCut-style): sets aspect + resolution
/// together. [exportHeight] is the height handed to `settingsFor`,
/// chosen so the resulting frame is the platform-standard size:
/// TikTok/Reels 1080x1920, YouTube 1920x1080, Square 1080x1080.
enum ExportPreset {
  tiktokReels('TikTok / Reels', AspectPreset.vertical, 1920),
  youtube('YouTube', AspectPreset.wide, 1080),
  square('Square', AspectPreset.square, 1080);

  const ExportPreset(this.label, this.aspect, this.exportHeight);
  final String label;
  final AspectPreset aspect;
  final int exportHeight;

  String get resolutionLabel {
    final width = (exportHeight * aspect.ratio).round();
    return '${width.isOdd ? width - 1 : width}×$exportHeight';
  }
}

/// One clip on the timeline. [sourceDuration] is the full length of the
/// source media; [trimStart]/[trimEnd] select the used window inside it.
double _cleanDuration(double value) => value.isFinite && value > 0 ? value : 0;

/// Per-clip colour filter presets, rendered in export with FFmpeg `eq`
/// (and `hue` for mono). Preview approximates them with a colour
/// matrix; export remains the reference render.
enum FilterPreset {
  none('None', 'Basic'),
  vivid('Vivid', 'Basic'),
  warm('Warm', 'Basic'),
  cool('Cool', 'Basic'),
  mono('Mono', 'Basic'),
  sunset('Sunset', 'Warm'),
  golden('Golden hour', 'Warm'),
  vintage('Vintage film', 'Warm'),
  forest('Forest', 'Cool'),
  pastel('Pastel', 'Cool'),
  noir('Noir', 'Drama'),
  dramatic('Dramatic', 'Drama');

  const FilterPreset(this.label, this.group);
  final String label;

  /// Picker group heading (Basic/Warm/Cool/Drama).
  final String group;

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

/// Transition into a clip from the previous clip, rendered in export
/// with FFmpeg `xfade` (video) + `acrossfade` (audio). The overlap
/// shrinks total timeline duration by the transition duration;
/// caption cue times and the music trim use that adjusted timeline.
enum TransitionType {
  none('None', ''),
  fade('Fade', 'fade'),
  dissolve('Dissolve', 'dissolve'),
  slide('Slide', 'slideleft'),
  wipe('Wipe', 'wipeleft'),
  smooth('Smooth slide', 'smoothleft'),
  circle('Circle open', 'circleopen'),
  radial('Radial', 'radial'),
  fadeBlack('Fade to black', 'fadeblack');

  const TransitionType(this.label, this.xfadeName);
  final String label;

  /// FFmpeg xfade transition name (empty for none).
  final String xfadeName;

  static TransitionType fromName(String? name) => TransitionType.values
      .firstWhere((t) => t.name == name, orElse: () => TransitionType.none);
}

double cleanTransitionDuration(double v) =>
    v.isFinite ? v.clamp(0.0, 2.0).toDouble() : 0.0;

/// Where a sticker (emoji/text) is burned into the export frame.
enum StickerPosition {
  topRight('Top right'),
  topLeft('Top left'),
  bottomRight('Bottom right'),
  center('Center');

  const StickerPosition(this.label);
  final String label;

  static StickerPosition fromName(String? name) =>
      StickerPosition.values.firstWhere(
        (p) => p.name == name,
        orElse: () => StickerPosition.topRight,
      );
}

/// Built-in sticker presets. Emoji rendering in export depends on
/// the system font having colour-emoji glyphs; plain-text stickers
/// always render. The preview shows them as text either way.
const List<String> stickerPresets = [
  '⭐',
  '❤️',
  '🔥',
  '👍',
  '🎉',
  '😂',
  '💯',
  '✨',
  '🙏',
  '🎬',
  '🎵',
  '🍜',
  '✈️',
  '🎂',
  '🛒',
  '🏆',
];

/// Basic text templates: applying one sets the clip text overlay to
/// the sample, which the user then edits. No fake styling claims —
/// export drawtext style is the same for all templates.
const List<({String label, String text})> textTemplates = [
  (label: 'Title', text: '✨ My Title ✨'),
  (label: 'Day vlog', text: 'Day 1 — My Vlog'),
  (label: 'Quote', text: '“Never give up”'),
  (label: 'Thanks', text: 'Thanks for watching! 🙏'),
  (label: 'Subscribe', text: 'Subscribe for more ▶'),
  (label: 'မင်္ဂလာပါ', text: 'မင်္ဂလာပါ 🙏'),
  (label: 'ကျေးဇူးတင်ပါတယ်', text: 'ကျေးဇူးတင်ပါတယ် 🙏'),
  (label: 'Food', text: '🍜 စားကြမယ်!'),
  (label: 'Travel', text: '✈️ ခရီးသွား မှတ်တမ်း'),
  (label: 'Birthday', text: '🎂 Happy Birthday!'),
  (label: 'Sale', text: '🛒 အထူးလျှော့စျေး!'),
  (label: 'Before / After', text: 'Before → After'),
  (label: 'Part 2', text: 'Part 2 ဆက်ရန် ▶'),
];

double cleanFreezeDuration(double v) =>
    v.isFinite ? v.clamp(0.5, 10.0).toDouble() : 2.0;

double cleanKeyframeScale(double v) =>
    v.isFinite ? v.clamp(0.25, 3.0).toDouble() : 1.0;
double cleanKeyframeOffset(double v) =>
    v.isFinite ? v.clamp(-1.0, 1.0).toDouble() : 0.0;
double cleanKeyframeOpacity(double v) =>
    v.isFinite ? v.clamp(0.0, 1.0).toDouble() : 1.0;

/// Easing curve from one keyframe to the next (preview + export
/// use the same polynomial, so motion matches).
enum KeyframeEasing {
  linear('Linear'),
  easeIn('Ease in'),
  easeOut('Ease out'),
  easeInOut('Ease in-out'),
  smooth('Smooth');

  const KeyframeEasing(this.label);
  final String label;
  static KeyframeEasing fromName(String? n) => KeyframeEasing.values.firstWhere(
    (e) => e.name == n,
    orElse: () => KeyframeEasing.linear,
  );

  double apply(double f) {
    final x = f.clamp(0.0, 1.0).toDouble();
    return switch (this) {
      KeyframeEasing.linear => x,
      KeyframeEasing.easeIn => x * x,
      KeyframeEasing.easeOut => 1 - (1 - x) * (1 - x),
      KeyframeEasing.easeInOut =>
        x < 0.5 ? 2 * x * x : 1 - 2 * (1 - x) * (1 - x),
      KeyframeEasing.smooth => x * x * (3 - 2 * x),
    };
  }
}

/// Chroma key (green/blue screen) removed in export with FFmpeg
/// `chromakey` + `despill`, composited over [Clip.backgroundPath]
/// when set, else black. Preview shows
/// a badge only — it cannot key the decoded surface honestly.
enum ChromaKeyPreset {
  none('Off', ''),
  green('Green screen', '0x00FF00'),
  blue('Blue screen', '0x0000FF');

  const ChromaKeyPreset(this.label, this.ffmpegColor);
  final String label;
  final String ffmpegColor;
  static ChromaKeyPreset fromName(String? n) => ChromaKeyPreset.values
      .firstWhere((e) => e.name == n, orElse: () => ChromaKeyPreset.none);
}

double cleanChromaSimilarity(double v) =>
    v.isFinite ? v.clamp(0.05, 0.6).toDouble() : 0.25;

/// Shape mask: outside the shape becomes transparent in export
/// (background media when set, else black; FFmpeg
/// `geq` alpha), preview clips to the same shape approximately.
enum MaskShape {
  none('No mask'),
  circle('Circle'),
  rounded('Rounded'),
  rectangle('Rectangle');

  const MaskShape(this.label);
  final String label;
  static MaskShape fromName(String? n) => MaskShape.values.firstWhere(
    (e) => e.name == n,
    orElse: () => MaskShape.none,
  );
}

/// Final-mix audio EQ preset (export only, FFmpeg `equalizer`
/// bands applied to the finished mix, before loudnorm when on).
enum AudioEqPreset {
  none('No EQ'),
  bassBoost('Bass boost'),
  voice('Voice'),
  bright('Bright');

  const AudioEqPreset(this.label);
  final String label;
  static AudioEqPreset fromName(String? n) => AudioEqPreset.values.firstWhere(
    (e) => e.name == n,
    orElse: () => AudioEqPreset.none,
  );
}

/// Corner a picture-in-picture overlay sits in (export overlay).
enum OverlayPosition {
  topLeft('Top left'),
  topRight('Top right'),
  bottomLeft('Bottom left'),
  bottomRight('Bottom right');

  const OverlayPosition(this.label);
  final String label;
  static OverlayPosition fromName(String? n) =>
      OverlayPosition.values.firstWhere(
        (e) => e.name == n,
        orElse: () => OverlayPosition.bottomRight,
      );
}

/// Export fps choices offered in the UI (plan clamps 1-120).
const List<int> exportFpsChoices = [24, 30, 60];

int cleanExportFps(int v) => v.clamp(1, 120);

/// PIP overlay width as a fraction of frame width.
double cleanOverlayScale(double v) =>
    v.isFinite ? v.clamp(0.15, 0.5).toDouble() : 0.25;

double cleanOverlayTime(double v) =>
    v.isFinite ? v.clamp(0.0, 36000.0).toDouble() : 0.0;

/// True when [path] looks like a still image (looped as an extra
/// FFmpeg input) rather than a video. Extension-based, same set
/// media import accepts for photos.
bool isImageMediaPath(String path) {
  final clean = path.trim().toLowerCase();
  final dot = clean.lastIndexOf('.');
  if (dot < 0 || dot == clean.length - 1) return false;
  return const {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
  }.contains(clean.substring(dot + 1));
}

/// One free keyframe on a clip: at [time] seconds into the clip's
/// timeline duration, the frame is scaled by [scale], shifted by
/// [offsetX]/[offsetY] (fractions of frame width/height, positive =
/// right/down) and shown at [opacity] over black. Values between
/// keyframes interpolate linearly; before the first / after the
/// last point the nearest value holds. Export renders this with
/// FFmpeg `scale(eval=frame)` + animated `crop` (and `geq` for
/// varying opacity); preview applies the same interpolation as a
/// transform + opacity. A single point is a static transform.
class Keyframe {
  Keyframe({
    required double time,
    double scale = 1,
    double offsetX = 0,
    double offsetY = 0,
    double opacity = 1,
    this.easing = KeyframeEasing.linear,
  }) : time = time.isFinite && time > 0 ? time : 0,
       scale = cleanKeyframeScale(scale),
       offsetX = cleanKeyframeOffset(offsetX),
       offsetY = cleanKeyframeOffset(offsetY),
       opacity = cleanKeyframeOpacity(opacity);

  double time;
  double scale;
  double offsetX;
  double offsetY;
  double opacity;

  /// Curve from this point to the next one.
  KeyframeEasing easing;

  Keyframe copy() => Keyframe(
    time: time,
    scale: scale,
    offsetX: offsetX,
    offsetY: offsetY,
    opacity: opacity,
    easing: easing,
  );

  bool get isIdentity =>
      scale == 1 && offsetX == 0 && offsetY == 0 && opacity == 1;
}

/// Keyframes sorted by time, near-duplicate times (<1ms) collapsed
/// keeping the last one added at that time.
List<Keyframe> sortedKeyframes(List<Keyframe> keyframes) {
  final sorted = [...keyframes]..sort((a, b) => a.time.compareTo(b.time));
  final out = <Keyframe>[];
  for (final k in sorted) {
    if (out.isNotEmpty && (k.time - out.last.time).abs() < 0.001) {
      out[out.length - 1] = k;
    } else {
      out.add(k);
    }
  }
  return out;
}

/// Interpolated keyframe values at [t] seconds into the clip.
/// Returns identity values when there are no keyframes.
({double scale, double offsetX, double offsetY, double opacity}) keyframeAt(
  List<Keyframe> keyframes,
  double t,
) {
  final ks = sortedKeyframes(keyframes);
  if (ks.isEmpty || !t.isFinite) {
    return (scale: 1, offsetX: 0, offsetY: 0, opacity: 1);
  }
  ({double scale, double offsetX, double offsetY, double opacity}) of(
    Keyframe k,
  ) => (
    scale: cleanKeyframeScale(k.scale),
    offsetX: cleanKeyframeOffset(k.offsetX),
    offsetY: cleanKeyframeOffset(k.offsetY),
    opacity: cleanKeyframeOpacity(k.opacity),
  );
  if (t <= ks.first.time) return of(ks.first);
  if (t >= ks.last.time) return of(ks.last);
  for (var i = 0; i + 1 < ks.length; i++) {
    final a = ks[i];
    final b = ks[i + 1];
    if (t >= a.time && t <= b.time) {
      final span = b.time - a.time;
      final f = a.easing.apply(span <= 0 ? 0.0 : (t - a.time) / span);
      double lerp(double x, double y) => x + (y - x) * f;
      return (
        scale: lerp(a.scale, b.scale),
        offsetX: lerp(a.offsetX, b.offsetX),
        offsetY: lerp(a.offsetY, b.offsetY),
        opacity: lerp(a.opacity, b.opacity),
      );
    }
  }
  return of(ks.last);
}

/// Split keyframes at clip-local [offset] for clip splitting: the
/// left half keeps points up to the cut, the right half gets later
/// points shifted to its own timeline, and both get the
/// interpolated boundary value so motion stays continuous.
({List<Keyframe> left, List<Keyframe> right}) splitKeyframes(
  List<Keyframe> keyframes,
  double offset,
) {
  final ks = sortedKeyframes(keyframes);
  if (ks.isEmpty) return (left: const [], right: const []);
  final at = keyframeAt(ks, offset);
  Keyframe boundary(double time) => Keyframe(
    time: time,
    scale: at.scale,
    offsetX: at.offsetX,
    offsetY: at.offsetY,
    opacity: at.opacity,
  );
  return (
    left: [
      for (final k in ks)
        if (k.time < offset - 0.001) k.copy(),
      boundary(offset),
    ],
    right: [
      boundary(0),
      for (final k in ks)
        if (k.time > offset + 0.001) k.copy()..time = k.time - offset,
    ],
  );
}

/// Basic keyframe-style animation preset per clip, rendered in
/// export with FFmpeg `zoompan` (slow zoom across the whole clip).
/// This is a preset, not a free keyframe editor — the UI says so.
enum AnimationPreset {
  none('None'),
  zoomIn('Zoom in'),
  zoomOut('Zoom out'),
  panLeft('Pan left'),
  panRight('Pan right'),
  pulse('Pulse zoom');

  const AnimationPreset(this.label);
  final String label;

  static AnimationPreset fromName(String? name) => AnimationPreset.values
      .firstWhere((a) => a.name == name, orElse: () => AnimationPreset.none);
}

/// Caption burn-in style presets (size / colour / position).
/// [forceStyle] is the ASS `force_style` value for FFmpeg's
/// `subtitles` filter (colours are ASS `&HAABBGGRR`); the preview
/// fields approximate the same look in the editor. Export is the
/// reference render.
enum CaptionStylePreset {
  classic(
    'Classic',
    forceStyle:
        'FontSize=18,PrimaryColour=&HFFFFFF,OutlineColour=&H80000000,'
        'BorderStyle=1,Outline=2,Bold=0,Alignment=2,MarginV=24',
    previewFontSize: 16,
    previewColorArgb: 0xFFFFFFFF,
    previewBold: false,
    position: CaptionPosition.bottom,
  ),
  largeYellow(
    'Large yellow',
    forceStyle:
        'FontSize=24,PrimaryColour=&H0000FFFF,OutlineColour=&H80000000,'
        'BorderStyle=1,Outline=2,Bold=1,Alignment=2,MarginV=32',
    previewFontSize: 22,
    previewColorArgb: 0xFFFFFF00,
    previewBold: true,
    position: CaptionPosition.bottom,
  ),
  topWhite(
    'Top white',
    forceStyle:
        'FontSize=16,PrimaryColour=&HFFFFFF,OutlineColour=&H80000000,'
        'BorderStyle=1,Outline=2,Bold=0,Alignment=8,MarginV=24',
    previewFontSize: 14,
    previewColorArgb: 0xFFFFFFFF,
    previewBold: false,
    position: CaptionPosition.top,
  ),
  centerCyan(
    'Center cyan',
    forceStyle:
        'FontSize=22,PrimaryColour=&H00FFE500,OutlineColour=&H80000000,'
        'BorderStyle=1,Outline=3,Bold=1,Alignment=5,MarginV=0',
    previewFontSize: 20,
    previewColorArgb: 0xFF00E5FF,
    previewBold: true,
    position: CaptionPosition.center,
  ),
  karaoke(
    'Karaoke (word highlight)',
    forceStyle:
        'FontSize=22,PrimaryColour=&H0000FFFF,SecondaryColour=&HFFFFFF,'
        'OutlineColour=&H80000000,BorderStyle=1,Outline=2,Bold=1,'
        'Alignment=2,MarginV=32',
    previewFontSize: 20,
    previewColorArgb: 0xFFFFFF00,
    previewBold: true,
    position: CaptionPosition.bottom,
  ),
  neonPink(
    'Neon pink',
    forceStyle:
        'FontSize=23,PrimaryColour=&H00B469FF,OutlineColour=&H80000000,'
        'BorderStyle=1,Outline=3,Bold=1,Alignment=2,MarginV=32',
    previewFontSize: 21,
    previewColorArgb: 0xFFFF69B4,
    previewBold: true,
    position: CaptionPosition.bottom,
  ),
  boxed(
    'Boxed',
    forceStyle:
        'FontSize=19,PrimaryColour=&HFFFFFF,BackColour=&H80000000,'
        'BorderStyle=3,Outline=1,Shadow=0,Bold=1,Alignment=2,MarginV=28',
    previewFontSize: 17,
    previewColorArgb: 0xFFFFFFFF,
    previewBold: true,
    position: CaptionPosition.bottom,
  ),
  minimal(
    'Minimal',
    forceStyle:
        'FontSize=14,PrimaryColour=&HFFFFFF,OutlineColour=&H80000000,'
        'BorderStyle=1,Outline=1,Bold=0,Alignment=2,MarginV=18',
    previewFontSize: 13,
    previewColorArgb: 0xFFFFFFFF,
    previewBold: false,
    position: CaptionPosition.bottom,
  );

  const CaptionStylePreset(
    this.label, {
    required this.forceStyle,
    required this.previewFontSize,
    required this.previewColorArgb,
    required this.previewBold,
    required this.position,
  });

  final String label;
  final String forceStyle;
  final double previewFontSize;
  final int previewColorArgb;
  final bool previewBold;
  final CaptionPosition position;

  static CaptionStylePreset fromName(String? name) =>
      CaptionStylePreset.values.firstWhere(
        (s) => s.name == name,
        orElse: () => CaptionStylePreset.classic,
      );
}

enum CaptionPosition { top, center, bottom }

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
    this.transitionIn = TransitionType.none,
    double transitionDuration = 0.5,
    this.sticker = '',
    this.stickerPosition = StickerPosition.topRight,
    this.freezeFrame = false,
    double freezeDuration = 2,
    this.noiseReduction = false,
    this.animation = AnimationPreset.none,
    List<Keyframe>? keyframes,
    this.chromaKey = ChromaKeyPreset.none,
    double chromaSimilarity = 0.25,
    this.maskShape = MaskShape.none,
    this.backgroundPath = '',
  }) : chromaSimilarity = cleanChromaSimilarity(chromaSimilarity),
       keyframes = keyframes ?? [],
       speed = cleanSpeed(speed),
       transitionDuration = cleanTransitionDuration(transitionDuration),
       freezeDuration = cleanFreezeDuration(freezeDuration),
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

  /// Transition from the previous clip into this one (ignored on
  /// the first clip). Overlap = [transitionDuration], clamped at
  /// export/timeline math so it never eats a whole clip.
  TransitionType transitionIn;
  double transitionDuration;

  /// Emoji/text sticker burned into export (empty = none).
  String sticker;
  StickerPosition stickerPosition;

  /// Freeze the first frame of the trim window for
  /// [freezeDuration] seconds (silent; music can cover it).
  /// Timeline duration becomes [freezeDuration] when on.
  bool freezeFrame;
  double freezeDuration;

  /// Denoise this clip's audio in export (FFmpeg `afftdn`).
  /// No effect on silent/image/frozen clips (generated silence).
  bool noiseReduction;

  /// Zoom in/out animation preset across the clip (export
  /// `zoompan`, preview scale). Basic keyframe preset only.
  AnimationPreset animation;

  /// Free keyframes (scale/position/opacity over clip time).
  /// Applied after the zoom preset in export and preview.
  List<Keyframe> keyframes;

  /// Green/blue screen keying in export (over background/black).
  ChromaKeyPreset chromaKey;
  double chromaSimilarity;

  /// Shape mask in export + preview clip.
  MaskShape maskShape;

  /// Background image/video composited behind this clip in export
  /// when chroma key or a mask shape is on (the keyed/masked
  /// foreground keeps its alpha and is overlaid on this media,
  /// scaled/cropped to the frame). Empty = key/mask over black
  /// (v0.6 behaviour). Ignored without chroma/mask. Preview shows
  /// a badge only — compositing renders in export.
  String backgroundPath;

  bool get hasBackgroundComposite =>
      backgroundPath.trim().isNotEmpty &&
      (chromaKey != ChromaKeyPreset.none || maskShape != MaskShape.none);

  bool get isImage => kind == ClipKind.image;
  bool get isFrozen => freezeFrame && !isImage;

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
      : isFrozen
      ? cleanFreezeDuration(freezeDuration)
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
    TransitionType? transitionIn,
    double? transitionDuration,
    String? sticker,
    StickerPosition? stickerPosition,
    bool? freezeFrame,
    double? freezeDuration,
    bool? noiseReduction,
    AnimationPreset? animation,
    List<Keyframe>? keyframes,
    ChromaKeyPreset? chromaKey,
    double? chromaSimilarity,
    MaskShape? maskShape,
    String? backgroundPath,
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
      transitionIn: transitionIn ?? this.transitionIn,
      transitionDuration: transitionDuration ?? this.transitionDuration,
      sticker: sticker ?? this.sticker,
      stickerPosition: stickerPosition ?? this.stickerPosition,
      freezeFrame: freezeFrame ?? this.freezeFrame,
      freezeDuration: freezeDuration ?? this.freezeDuration,
      noiseReduction: noiseReduction ?? this.noiseReduction,
      animation: animation ?? this.animation,
      keyframes: keyframes ?? [for (final k in this.keyframes) k.copy()],
      chromaKey: chromaKey ?? this.chromaKey,
      chromaSimilarity: chromaSimilarity ?? this.chromaSimilarity,
      maskShape: maskShape ?? this.maskShape,
      backgroundPath: backgroundPath ?? this.backgroundPath,
    );
  }
}

/// One word with real timing from whisper token offsets (karaoke).
/// Never invented: only present when whisper `-ojf` token data exists.
class CaptionWord {
  CaptionWord({required this.text, required double start, required double end})
    : start = start.isFinite && start > 0 ? start : 0,
      end = end.isFinite && end > 0 ? end : 0 {
    if (this.end < this.start) this.end = this.start;
  }
  final String text;
  double start;
  double end;
}

/// One caption/subtitle cue on the project timeline (seconds).
class CaptionCue {
  CaptionCue({
    required this.id,
    required double start,
    required double end,
    required this.text,
    List<CaptionWord>? words,
  }) : words = words ?? const [],
       start = start.isFinite && start > 0 ? start : 0,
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

  /// Word-level timing for karaoke burn-in (empty when unavailable).
  final List<CaptionWord> words;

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

enum AudioTrackKind {
  music('Music'),
  voice('Voice');

  const AudioTrackKind(this.label);
  final String label;
  static AudioTrackKind fromName(String? n) =>
      n == 'voice' ? AudioTrackKind.voice : AudioTrackKind.music;
}

double cleanStartOffset(double v) =>
    v.isFinite ? v.clamp(0.0, 3600.0).toDouble() : 0.0;

/// One extra audio track (music or voice-over) mixed in export with
/// `amix`; [startOffset] delays it on the timeline (`adelay`).
class AudioTrack {
  AudioTrack({
    required this.id,
    required this.name,
    required this.sourcePath,
    this.kind = AudioTrackKind.music,
    double volume = 0.5,
    double startOffset = 0,
    this.loop = true,
    this.sourceDuration,
    List<double> beatMarkers = const [],
  }) : volume = cleanVolume(volume),
       startOffset = cleanStartOffset(startOffset),
       beatMarkers = [
         for (final b in beatMarkers)
           if (b.isFinite && b >= 0) b,
       ]..sort();

  final String id;
  final String name;
  final String sourcePath;
  final AudioTrackKind kind;
  double volume;
  double startOffset;
  bool loop;
  final double? sourceDuration;

  /// Detected beat times (seconds from file start, music tracks).
  /// Empty until Detect beats runs; persisted in the project.
  List<double> beatMarkers;

  AudioTrack copyWith({
    double? volume,
    double? startOffset,
    bool? loop,
    AudioTrackKind? kind,
    List<double>? beatMarkers,
  }) => AudioTrack(
    id: id,
    name: name,
    sourcePath: sourcePath,
    kind: kind ?? this.kind,
    volume: volume ?? this.volume,
    startOffset: startOffset ?? this.startOffset,
    loop: loop ?? this.loop,
    sourceDuration: sourceDuration,
    beatMarkers: beatMarkers ?? List.of(this.beatMarkers),
  );
}

/// A timeline range where music should duck (a caption cue —
/// someone is speaking). Seconds on the output timeline.
class DuckRange {
  const DuckRange(this.start, this.end);
  final double start;
  final double end;
}

class ExportSettings {
  const ExportSettings({
    this.width = 1080,
    this.height = 1920,
    this.fps = 30,
    this.videoBitrateKbps = 8000,
    this.fitMode = FitMode.pad,
    this.burnCaptions = false,
    this.captionStyle = CaptionStylePreset.classic,
    this.backgroundTrack,
    this.audioTracks = const [],
    this.duckMusic = true,
    this.duckRanges = const [],
    this.audioEq = AudioEqPreset.none,
    this.loudnorm = false,
    this.overlayPath = '',
    this.overlayPosition = OverlayPosition.bottomRight,
    this.overlayScale = 0.25,
    this.overlayStart = 0,
    this.overlayDuration = 0,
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

  /// Burn-in caption style preset (size/colour/position).
  final CaptionStylePreset captionStyle;

  /// Optional background music mixed under clip audio in export.
  final BackgroundTrack? backgroundTrack;

  /// Extra music/voice tracks with start offset + volume (multi-track).
  final List<AudioTrack> audioTracks;

  /// Auto-duck music under voice tracks (FFmpeg sidechaincompress)
  /// and under [duckRanges] caption cues (volume envelope).
  final bool duckMusic;

  /// Caption-cue ranges where music ducks, even without a voice
  /// track (the speech is in the clip audio).
  final List<DuckRange> duckRanges;

  /// Final-mix EQ preset (FFmpeg equalizer bands, export only).
  final AudioEqPreset audioEq;

  /// Single-pass loudness normalization of the final mix
  /// (FFmpeg `loudnorm=I=-14:TP=-1.5:LRA=11`). Single-pass is an
  /// approximation of the two-pass measured workflow.
  final bool loudnorm;

  /// Picture-in-picture overlay media (image looped, or video),
  /// composited over the finished timeline in export. Empty = none.
  /// Its audio is not mixed. Preview does not show it.
  final String overlayPath;
  final OverlayPosition overlayPosition;

  /// Overlay width as a fraction of frame width (0.15-0.5).
  final double overlayScale;

  /// Overlay window on the output timeline (seconds).
  /// [overlayDuration] 0 = until the end of the timeline.
  final double overlayStart;
  final double overlayDuration;

  bool get hasOverlay => overlayPath.trim().isNotEmpty;

  /// All extra tracks to mix: legacy background track first, then
  /// [audioTracks]. Empty-path tracks are dropped at export.
  List<AudioTrack> get effectiveAudioTracks => [
    if (backgroundTrack != null)
      AudioTrack(
        id: 'background',
        name: backgroundTrack!.name,
        sourcePath: backgroundTrack!.sourcePath,
        volume: backgroundTrack!.volume,
        sourceDuration: backgroundTrack!.sourceDuration,
      ),
    ...audioTracks,
  ];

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
