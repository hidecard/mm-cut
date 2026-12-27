/// One-tap project templates (CapCut-style): aspect + resolution,
/// caption style, clip look (filter/transition/animation) and a
/// bundled music loop, applied together. Everything stays editable
/// afterwards — a template is just starting settings, never a lock
/// and never fake content: the only text it adds is an editable
/// sample title on the first clip / caption cue.
library;

import 'models.dart';
import 'music_library.dart';
import 'project_file.dart';

class ProjectTemplate {
  const ProjectTemplate({
    required this.id,
    required this.label,
    required this.burmeseLabel,
    required this.description,
    required this.aspect,
    required this.exportHeight,
    required this.captionStyle,
    required this.burnCaptions,
    required this.fitMode,
    required this.filter,
    required this.transition,
    required this.animation,
    required this.musicLoopId,
    required this.sampleTitle,
  });

  final String id;
  final String label;
  final String burmeseLabel;
  final String description;
  final AspectPreset aspect;
  final int exportHeight;
  final CaptionStylePreset captionStyle;
  final bool burnCaptions;
  final FitMode fitMode;
  final FilterPreset filter;
  final TransitionType transition;
  final AnimationPreset animation;

  /// Bundled procedural loop id (see music_library.dart).
  final String musicLoopId;
  final String sampleTitle;

  BundledLoop? get musicLoop => bundledLoopById(musicLoopId);

  String get resolutionLabel {
    final width = (exportHeight * aspect.ratio).round();
    return '${aspect.label} · ${width.isOdd ? width - 1 : width}×$exportHeight';
  }

  /// Apply to [base], returning a new project. [musicTrack] is the
  /// already-generated bundled-loop track (null on web, where the
  /// loop file cannot be written — settings still apply and the UI
  /// says music was skipped). Existing user music is kept; the
  /// template loop is only added when no track uses it yet.
  MmCutProject apply(MmCutProject base, {AudioTrack? musicTrack}) {
    final clips = [for (final c in base.clips) c.copyWith()];
    for (var i = 0; i < clips.length; i++) {
      clips[i].filter = filter;
      clips[i].animation = animation;
      if (i > 0) {
        clips[i].transitionIn = transition;
        clips[i].transitionDuration = 0.5;
      }
      if (i == 0 && clips[i].textOverlay.trim().isEmpty) {
        clips[i].textOverlay = sampleTitle;
      }
    }
    final cues = base.cues.isEmpty
        ? [
            CaptionCue(
              id: 'cue-template-$id',
              start: 0,
              end: 3,
              text: sampleTitle,
            ),
          ]
        : [
            for (final c in base.cues)
              CaptionCue(
                id: c.id,
                start: c.start,
                end: c.end,
                text: c.text,
                words: c.words,
              ),
          ];
    final tracks = [for (final t in base.audioTracks) t.copyWith()];
    if (musicTrack != null &&
        !tracks.any((t) => t.sourcePath == musicTrack.sourcePath)) {
      tracks.add(musicTrack);
    }
    return MmCutProject(
      clips: clips,
      cues: cues,
      aspect: aspect,
      exportHeight: exportHeight,
      fitMode: fitMode,
      burnCaptions: burnCaptions,
      captionStyle: captionStyle,
      selectedIndex: base.selectedIndex,
      audioTracks: tracks,
      duckMusic: base.duckMusic,
      exportFps: base.exportFps,
      audioEq: base.audioEq,
      loudnorm: base.loudnorm,
      overlayPath: base.overlayPath,
      overlayPosition: base.overlayPosition,
      overlayScale: base.overlayScale,
      overlayStart: base.overlayStart,
      overlayDuration: base.overlayDuration,
    );
  }
}

const projectTemplates = <ProjectTemplate>[
  ProjectTemplate(
    id: 'tiktok-captions',
    label: 'TikTok Captions',
    burmeseLabel: 'TikTok စာတန်းထိုး',
    description: '9:16, big yellow captions, vivid look, upbeat loop',
    aspect: AspectPreset.vertical,
    exportHeight: 1920,
    captionStyle: CaptionStylePreset.largeYellow,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.vivid,
    transition: TransitionType.fade,
    animation: AnimationPreset.none,
    musicLoopId: 'upbeat-pluck',
    sampleTitle: '✨ My TikTok ✨',
  ),
  ProjectTemplate(
    id: 'youtube-vlog',
    label: 'YouTube Vlog',
    burmeseLabel: 'YouTube Vlog',
    description: '16:9, classic captions, warm look, calm loop',
    aspect: AspectPreset.wide,
    exportHeight: 1080,
    captionStyle: CaptionStylePreset.classic,
    burnCaptions: true,
    fitMode: FitMode.pad,
    filter: FilterPreset.warm,
    transition: TransitionType.dissolve,
    animation: AnimationPreset.none,
    musicLoopId: 'calm-pad',
    sampleTitle: 'Day 1 — My Vlog',
  ),
  ProjectTemplate(
    id: 'square-promo',
    label: 'Square Promo',
    burmeseLabel: 'စတုရန်း ကြော်ငြာ',
    description: '1:1, center captions, vivid, slide transitions',
    aspect: AspectPreset.square,
    exportHeight: 1080,
    captionStyle: CaptionStylePreset.centerCyan,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.vivid,
    transition: TransitionType.slide,
    animation: AnimationPreset.none,
    musicLoopId: 'bright-arp',
    sampleTitle: '🔥 Special Offer 🔥',
  ),
  ProjectTemplate(
    id: 'karaoke',
    label: 'Karaoke Sing',
    burmeseLabel: 'ကာရာအိုကေ',
    description: '9:16, word-highlight karaoke captions, happy loop',
    aspect: AspectPreset.vertical,
    exportHeight: 1920,
    captionStyle: CaptionStylePreset.karaoke,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.none,
    transition: TransitionType.fade,
    animation: AnimationPreset.none,
    musicLoopId: 'happy-strum',
    sampleTitle: '🎤 Sing Along 🎤',
  ),
  ProjectTemplate(
    id: 'cinematic',
    label: 'Cinematic',
    burmeseLabel: 'ရုပ်ရှင်ဆန်ဆန်',
    description: '16:9, top captions, cool look, slow zoom, deep loop',
    aspect: AspectPreset.wide,
    exportHeight: 1080,
    captionStyle: CaptionStylePreset.topWhite,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.cool,
    transition: TransitionType.dissolve,
    animation: AnimationPreset.zoomIn,
    musicLoopId: 'deep-pulse',
    sampleTitle: '🎬 My Film',
  ),
  ProjectTemplate(
    id: 'photo-slideshow',
    label: 'Photo Slideshow',
    burmeseLabel: 'ဓာတ်ပုံ Slideshow',
    description: '9:16, warm photos, fade + slow zoom, gentle bells',
    aspect: AspectPreset.vertical,
    exportHeight: 1920,
    captionStyle: CaptionStylePreset.classic,
    burnCaptions: false,
    fitMode: FitMode.crop,
    filter: FilterPreset.warm,
    transition: TransitionType.fade,
    animation: AnimationPreset.zoomIn,
    musicLoopId: 'morning-bells',
    sampleTitle: '📸 My Memories',
  ),
  ProjectTemplate(
    id: 'food-review',
    label: 'Food Review',
    burmeseLabel: 'အစားအသောက်',
    description: '9:16, golden look, boxed captions, happy loop',
    aspect: AspectPreset.vertical,
    exportHeight: 1920,
    captionStyle: CaptionStylePreset.boxed,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.golden,
    transition: TransitionType.wipe,
    animation: AnimationPreset.pulse,
    musicLoopId: 'happy-strum',
    sampleTitle: '🍜 စားကြမယ်!',
  ),
  ProjectTemplate(
    id: 'travel-diary',
    label: 'Travel Diary',
    burmeseLabel: 'ခရီးသွား မှတ်တမ်း',
    description: '16:9, forest look, pan, calm loop',
    aspect: AspectPreset.wide,
    exportHeight: 1080,
    captionStyle: CaptionStylePreset.minimal,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.forest,
    transition: TransitionType.smooth,
    animation: AnimationPreset.panRight,
    musicLoopId: 'calm-pad',
    sampleTitle: '✈️ ခရီးသွား မှတ်တမ်း',
  ),
  ProjectTemplate(
    id: 'birthday',
    label: 'Birthday',
    burmeseLabel: 'မွေးနေ့',
    description: '9:16, pastel, neon captions, circle transitions',
    aspect: AspectPreset.vertical,
    exportHeight: 1920,
    captionStyle: CaptionStylePreset.neonPink,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.pastel,
    transition: TransitionType.circle,
    animation: AnimationPreset.zoomIn,
    musicLoopId: 'morning-bells',
    sampleTitle: '🎂 Happy Birthday!',
  ),
  ProjectTemplate(
    id: 'product-sale',
    label: 'Product Sale',
    burmeseLabel: 'ပစ္စည်း ကြော်ငြာ',
    description: '1:1, sunset vivid, boxed captions, upbeat loop',
    aspect: AspectPreset.square,
    exportHeight: 1080,
    captionStyle: CaptionStylePreset.boxed,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.sunset,
    transition: TransitionType.slide,
    animation: AnimationPreset.pulse,
    musicLoopId: 'upbeat-pluck',
    sampleTitle: '🛒 အထူးလျှော့စျေး!',
  ),
  ProjectTemplate(
    id: 'noir-story',
    label: 'Noir Story',
    burmeseLabel: 'အဖြူအမည်း ဇာတ်လမ်း',
    description: '16:9, noir mono vignette, fade-to-black, deep loop',
    aspect: AspectPreset.wide,
    exportHeight: 1080,
    captionStyle: CaptionStylePreset.topWhite,
    burnCaptions: true,
    fitMode: FitMode.crop,
    filter: FilterPreset.noir,
    transition: TransitionType.fadeBlack,
    animation: AnimationPreset.panLeft,
    musicLoopId: 'deep-pulse',
    sampleTitle: '🎬 Noir Story',
  ),
  ProjectTemplate(
    id: 'vintage-memory',
    label: 'Vintage Memory',
    burmeseLabel: 'အမှတ်တရ ဟောင်း',
    description: '9:16, vintage film, radial transitions, lofi loop',
    aspect: AspectPreset.vertical,
    exportHeight: 1920,
    captionStyle: CaptionStylePreset.classic,
    burnCaptions: false,
    fitMode: FitMode.crop,
    filter: FilterPreset.vintage,
    transition: TransitionType.radial,
    animation: AnimationPreset.zoomOut,
    musicLoopId: 'lofi-chords',
    sampleTitle: '📸 အမှတ်တရများ',
  ),
];

ProjectTemplate? projectTemplateById(String id) {
  for (final t in projectTemplates) {
    if (t.id == id) return t;
  }
  return null;
}
