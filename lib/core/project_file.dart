/// Project save/load as JSON (`.mmcut.json`).
///
/// The file stores the timeline (clips with trims/effects/audio
/// presence), caption cues, and editor/export settings. Media files
/// are referenced by path only — never embedded — so a project moved
/// to another machine needs its media at the same paths (or re-import).
/// Demo clips (`demo://`) round-trip as demo clips.
library;

import 'dart:convert';

import 'models.dart';

const int projectFileVersion = 1;

class MmCutProject {
  MmCutProject({
    required this.clips,
    required this.cues,
    this.aspect = AspectPreset.vertical,
    this.exportHeight = 1920,
    this.fitMode = FitMode.pad,
    this.burnCaptions = false,
    this.captionStyle = CaptionStylePreset.classic,
    this.selectedIndex = 0,
    this.backgroundTrack,
    this.audioTracks = const [],
    this.duckMusic = true,
    this.exportFps = 30,
    this.audioEq = AudioEqPreset.none,
    this.loudnorm = false,
    this.overlayPath = '',
    this.overlayPosition = OverlayPosition.bottomRight,
    this.overlayScale = 0.25,
    this.overlayStart = 0,
    this.overlayDuration = 0,
  });

  final List<Clip> clips;
  final List<CaptionCue> cues;
  final AspectPreset aspect;
  final int exportHeight;
  final FitMode fitMode;
  final bool burnCaptions;
  final CaptionStylePreset captionStyle;
  final int selectedIndex;
  final BackgroundTrack? backgroundTrack;
  final List<AudioTrack> audioTracks;

  /// Auto-duck music under voice/captions in export.
  final bool duckMusic;

  /// Export frame rate (24/30/60 in the UI).
  final int exportFps;

  /// Final-mix EQ preset + single-pass loudnorm toggle (export).
  final AudioEqPreset audioEq;
  final bool loudnorm;

  /// PIP overlay media + placement/window (export; see
  /// [ExportSettings.overlayPath]). Empty path = no overlay.
  final String overlayPath;
  final OverlayPosition overlayPosition;
  final double overlayScale;
  final double overlayStart;
  final double overlayDuration;

  /// Deep copy (clips/cues are mutable in the editor).
  MmCutProject copy() => MmCutProject(
    clips: [for (final c in clips) c.copyWith()],
    cues: [
      for (final c in cues)
        CaptionCue(
          id: c.id,
          start: c.start,
          end: c.end,
          text: c.text,
          words: [
            for (final w in c.words)
              CaptionWord(text: w.text, start: w.start, end: w.end),
          ],
        ),
    ],
    aspect: aspect,
    exportHeight: exportHeight,
    fitMode: fitMode,
    burnCaptions: burnCaptions,
    captionStyle: captionStyle,
    selectedIndex: selectedIndex,
    backgroundTrack: backgroundTrack,
    audioTracks: [for (final t in audioTracks) t.copyWith()],
    duckMusic: duckMusic,
    exportFps: exportFps,
    audioEq: audioEq,
    loudnorm: loudnorm,
    overlayPath: overlayPath,
    overlayPosition: overlayPosition,
    overlayScale: overlayScale,
    overlayStart: overlayStart,
    overlayDuration: overlayDuration,
  );

  Map<String, Object?> toJson() => {
    'app': 'mm-cut',
    'version': projectFileVersion,
    'aspect': aspect.name,
    'exportHeight': exportHeight,
    'fitMode': fitMode.name,
    'burnCaptions': burnCaptions,
    'duckMusic': duckMusic,
    'exportFps': exportFps,
    'audioEq': audioEq.name,
    'loudnorm': loudnorm,
    'overlayPath': overlayPath,
    'overlayPosition': overlayPosition.name,
    'overlayScale': overlayScale,
    'overlayStart': overlayStart,
    'overlayDuration': overlayDuration,
    'captionStyle': captionStyle.name,
    'selectedIndex': selectedIndex,
    'backgroundTrack': backgroundTrack == null
        ? null
        : {
            'name': backgroundTrack!.name,
            'sourcePath': backgroundTrack!.sourcePath,
            'volume': backgroundTrack!.volume,
            'sourceDuration': backgroundTrack!.sourceDuration,
          },
    'audioTracks': [
      for (final t in audioTracks)
        {
          'id': t.id,
          'name': t.name,
          'sourcePath': t.sourcePath,
          'kind': t.kind.name,
          'volume': t.volume,
          'startOffset': t.startOffset,
          'loop': t.loop,
          'sourceDuration': t.sourceDuration,
          'beatMarkers': t.beatMarkers,
        },
    ],
    'clips': [
      for (final c in clips)
        {
          'id': c.id,
          'name': c.name,
          'sourcePath': c.sourcePath,
          'sourceDuration': c.sourceDuration,
          'trimStart': c.trimStart,
          'trimEnd': c.trimEnd,
          'speed': c.speed,
          'volume': c.volume,
          'filter': c.filter.name,
          'fadeIn': c.fadeIn,
          'fadeOut': c.fadeOut,
          'textOverlay': c.textOverlay,
          'hasAudio': c.hasAudio,
          'kind': c.kind.name,
          'imageDuration': c.imageDuration,
          'rotationDeg': c.rotationDeg,
          'flipH': c.flipH,
          'flipV': c.flipV,
          'reversed': c.reversed,
          'transitionIn': c.transitionIn.name,
          'transitionDuration': c.transitionDuration,
          'sticker': c.sticker,
          'stickerPosition': c.stickerPosition.name,
          'freezeFrame': c.freezeFrame,
          'freezeDuration': c.freezeDuration,
          'noiseReduction': c.noiseReduction,
          'animation': c.animation.name,
          'chromaKey': c.chromaKey.name,
          'chromaSimilarity': c.chromaSimilarity,
          'maskShape': c.maskShape.name,
          'backgroundPath': c.backgroundPath,
          'keyframes': [
            for (final k in c.keyframes)
              {
                'time': k.time,
                'scale': k.scale,
                'offsetX': k.offsetX,
                'offsetY': k.offsetY,
                'opacity': k.opacity,
                'easing': k.easing.name,
              },
          ],
        },
    ],
    'cues': [
      for (final c in cues)
        {
          'id': c.id,
          'start': c.start,
          'end': c.end,
          'text': c.text,
          'words': [
            for (final w in c.words)
              {'text': w.text, 'start': w.start, 'end': w.end},
          ],
        },
    ],
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Parse project JSON. Throws [FormatException] with a readable
  /// reason on anything invalid — a corrupt/foreign file never loads
  /// as a half-empty project.
  factory MmCutProject.decode(String text) {
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (e) {
      throw FormatException('Not a valid Mm Cut project file (JSON: $e)');
    }
    if (decoded is! Map) {
      throw const FormatException('Not a Mm Cut project file.');
    }
    final map = decoded;
    if (map['app'] != 'mm-cut') {
      throw const FormatException(
        'Not a Mm Cut project file (missing "app": "mm-cut").',
      );
    }
    final version = map['version'];
    if (version is! num || version.toInt() != projectFileVersion) {
      throw FormatException(
        'Unsupported project version: $version '
        '(this build reads version $projectFileVersion).',
      );
    }
    final rawClips = map['clips'];
    // Empty clip list is a valid blank project (home screen
    // "New project"); only a missing/mistyped list is corrupt.
    if (rawClips is! List) {
      throw const FormatException('Project has no clips list.');
    }
    double numOf(Object? v, double fallback) =>
        v is num && v.isFinite ? v.toDouble() : fallback;
    String strOf(Object? v, String fallback) =>
        v is String && v.isNotEmpty ? v : fallback;

    final clips = <Clip>[];
    for (var i = 0; i < rawClips.length; i++) {
      final raw = rawClips[i];
      if (raw is! Map) {
        throw FormatException('Clip ${i + 1} is malformed.');
      }
      final sourcePath = strOf(raw['sourcePath'], '');
      final sourceDuration = numOf(raw['sourceDuration'], 0);
      if (sourcePath.isEmpty || sourceDuration <= 0) {
        throw FormatException('Clip ${i + 1} has no source path/duration.');
      }
      clips.add(
        Clip(
          id: strOf(raw['id'], 'clip-${i + 1}'),
          name: strOf(raw['name'], 'Clip ${i + 1}'),
          sourcePath: sourcePath,
          sourceDuration: sourceDuration,
          trimStart: numOf(raw['trimStart'], 0),
          trimEnd: raw['trimEnd'] is num
              ? numOf(raw['trimEnd'], sourceDuration)
              : null,
          speed: numOf(raw['speed'], 1),
          volume: numOf(raw['volume'], 1),
          filter: FilterPreset.fromName(raw['filter']?.toString()),
          fadeIn: numOf(raw['fadeIn'], 0),
          fadeOut: numOf(raw['fadeOut'], 0),
          textOverlay: raw['textOverlay']?.toString() ?? '',
          hasAudio: raw['hasAudio'] is bool ? raw['hasAudio'] as bool : true,
          kind: ClipKind.fromName(raw['kind']?.toString()),
          imageDuration: numOf(raw['imageDuration'], 3),
          rotationDeg: raw['rotationDeg'] is num
              ? (raw['rotationDeg']! as num).toInt()
              : 0,
          flipH: raw['flipH'] == true,
          flipV: raw['flipV'] == true,
          reversed: raw['reversed'] == true,
          transitionIn: TransitionType.fromName(
            raw['transitionIn']?.toString(),
          ),
          transitionDuration: numOf(raw['transitionDuration'], 0.5),
          sticker: raw['sticker']?.toString() ?? '',
          stickerPosition: StickerPosition.fromName(
            raw['stickerPosition']?.toString(),
          ),
          freezeFrame: raw['freezeFrame'] == true,
          freezeDuration: numOf(raw['freezeDuration'], 2),
          noiseReduction: raw['noiseReduction'] == true,
          animation: AnimationPreset.fromName(raw['animation']?.toString()),
          chromaKey: ChromaKeyPreset.fromName(raw['chromaKey']?.toString()),
          chromaSimilarity: numOf(raw['chromaSimilarity'], 0.25),
          maskShape: MaskShape.fromName(raw['maskShape']?.toString()),
          backgroundPath: raw['backgroundPath']?.toString() ?? '',
          keyframes: [
            if (raw['keyframes'] is List)
              for (final k in raw['keyframes'] as List)
                if (k is Map)
                  Keyframe(
                    time: numOf(k['time'], 0),
                    scale: numOf(k['scale'], 1),
                    offsetX: numOf(k['offsetX'], 0),
                    offsetY: numOf(k['offsetY'], 0),
                    opacity: numOf(k['opacity'], 1),
                    easing: KeyframeEasing.fromName(k['easing']?.toString()),
                  ),
          ],
        ),
      );
    }
    final cues = <CaptionCue>[];
    final rawCues = map['cues'];
    if (rawCues is List) {
      for (var i = 0; i < rawCues.length; i++) {
        final raw = rawCues[i];
        if (raw is! Map) continue;
        cues.add(
          CaptionCue(
            id: strOf(raw['id'], 'cue-${i + 1}'),
            start: numOf(raw['start'], 0),
            end: numOf(raw['end'], 0),
            text: raw['text']?.toString() ?? '',
            words: [
              if (raw['words'] is List)
                for (final w in raw['words'] as List)
                  if (w is Map && w['text'] is String)
                    CaptionWord(
                      text: w['text'] as String,
                      start: numOf(w['start'], 0),
                      end: numOf(w['end'], 0),
                    ),
            ],
          ),
        );
      }
    }
    final aspect = AspectPreset.values.firstWhere(
      (a) => a.name == map['aspect'],
      orElse: () => AspectPreset.vertical,
    );
    final height = map['exportHeight'];
    return MmCutProject(
      clips: clips,
      cues: cues,
      aspect: aspect,
      exportHeight: height is num && height > 0 ? height.toInt() : 1920,
      fitMode: FitMode.fromName(map['fitMode']?.toString()),
      burnCaptions: map['burnCaptions'] == true,
      captionStyle: CaptionStylePreset.fromName(
        map['captionStyle']?.toString(),
      ),
      selectedIndex: map['selectedIndex'] is num && clips.isNotEmpty
          ? (map['selectedIndex']! as num).toInt().clamp(0, clips.length - 1)
          : 0,
      backgroundTrack: _decodeTrack(map['backgroundTrack']),
      audioTracks: _decodeAudioTracks(map['audioTracks']),
      duckMusic: map['duckMusic'] != false,
      // v0.7 export prefs; absent in older projects = defaults.
      exportFps: map['exportFps'] is num
          ? cleanExportFps((map['exportFps']! as num).toInt())
          : 30,
      audioEq: AudioEqPreset.fromName(map['audioEq']?.toString()),
      loudnorm: map['loudnorm'] == true,
      overlayPath: map['overlayPath']?.toString() ?? '',
      overlayPosition: OverlayPosition.fromName(
        map['overlayPosition']?.toString(),
      ),
      overlayScale: cleanOverlayScale(numOf(map['overlayScale'], 0.25)),
      overlayStart: cleanOverlayTime(numOf(map['overlayStart'], 0)),
      overlayDuration: cleanOverlayTime(numOf(map['overlayDuration'], 0)),
    );
  }
}

BackgroundTrack? _decodeTrack(Object? raw) {
  if (raw is! Map) return null;
  final path = raw['sourcePath'];
  if (path is! String || path.isEmpty) return null;
  double? dur;
  final d = raw['sourceDuration'];
  if (d is num && d.isFinite && d > 0) dur = d.toDouble();
  final v = raw['volume'];
  return BackgroundTrack(
    name: raw['name'] is String && (raw['name'] as String).isNotEmpty
        ? raw['name'] as String
        : path.split(RegExp(r'[/\\]')).last,
    sourcePath: path,
    volume: v is num && v.isFinite ? cleanVolume(v.toDouble()) : 0.5,
    sourceDuration: dur,
  );
}

List<AudioTrack> _decodeAudioTracks(Object? raw) {
  if (raw is! List) return const [];
  final tracks = <AudioTrack>[];
  for (var i = 0; i < raw.length; i++) {
    final t = raw[i];
    if (t is! Map) continue;
    final path = t['sourcePath'];
    if (path is! String || path.isEmpty) continue;
    double numOf(Object? v, double f) =>
        v is num && v.isFinite ? v.toDouble() : f;
    final d = t['sourceDuration'];
    tracks.add(
      AudioTrack(
        id: t['id'] is String ? t['id'] as String : 'track-${i + 1}',
        name: t['name'] is String && (t['name'] as String).isNotEmpty
            ? t['name'] as String
            : path.split(RegExp(r'[/\\]')).last,
        sourcePath: path,
        kind: AudioTrackKind.fromName(t['kind']?.toString()),
        volume: numOf(t['volume'], 0.5),
        startOffset: numOf(t['startOffset'], 0),
        loop: t['loop'] != false,
        sourceDuration: d is num && d.isFinite && d > 0 ? d.toDouble() : null,
        beatMarkers: [
          if (t['beatMarkers'] is List)
            for (final b in t['beatMarkers'] as List)
              if (b is num && b.isFinite && b >= 0) b.toDouble(),
        ],
      ),
    );
  }
  return tracks;
}

/// Undo/redo history over project snapshots (deep copies).
///
/// [record] after each edit; identical consecutive snapshots (by JSON)
/// are ignored so slider no-ops don't flood the stack. Capped at
/// [capacity] entries; recording after undo drops the redo branch.
class ProjectHistory {
  ProjectHistory({this.capacity = 50});

  final int capacity;
  final List<MmCutProject> _entries = [];
  int _index = -1;

  bool get canUndo => _index > 0;
  bool get canRedo => _index >= 0 && _index < _entries.length - 1;
  int get length => _entries.length;

  void record(MmCutProject project) {
    final snapshot = project.copy();
    if (_index >= 0 && _entries[_index].encode() == snapshot.encode()) {
      return;
    }
    if (_index < _entries.length - 1) {
      _entries.removeRange(_index + 1, _entries.length);
    }
    _entries.add(snapshot);
    if (_entries.length > capacity) {
      _entries.removeRange(0, _entries.length - capacity);
    }
    _index = _entries.length - 1;
  }

  /// Previous snapshot (deep copy), or null when nothing to undo.
  MmCutProject? undo() {
    if (!canUndo) return null;
    _index--;
    return _entries[_index].copy();
  }

  MmCutProject? redo() {
    if (!canRedo) return null;
    _index++;
    return _entries[_index].copy();
  }
}
