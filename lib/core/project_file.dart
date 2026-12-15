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
    this.selectedIndex = 0,
    this.backgroundTrack,
  });

  final List<Clip> clips;
  final List<CaptionCue> cues;
  final AspectPreset aspect;
  final int exportHeight;
  final FitMode fitMode;
  final bool burnCaptions;
  final int selectedIndex;
  final BackgroundTrack? backgroundTrack;

  /// Deep copy (clips/cues are mutable in the editor).
  MmCutProject copy() => MmCutProject(
    clips: [for (final c in clips) c.copyWith()],
    cues: [
      for (final c in cues)
        CaptionCue(id: c.id, start: c.start, end: c.end, text: c.text),
    ],
    aspect: aspect,
    exportHeight: exportHeight,
    fitMode: fitMode,
    burnCaptions: burnCaptions,
    selectedIndex: selectedIndex,
    backgroundTrack: backgroundTrack,
  );

  Map<String, Object?> toJson() => {
    'app': 'mm-cut',
    'version': projectFileVersion,
    'aspect': aspect.name,
    'exportHeight': exportHeight,
    'fitMode': fitMode.name,
    'burnCaptions': burnCaptions,
    'selectedIndex': selectedIndex,
    'backgroundTrack': backgroundTrack == null
        ? null
        : {
            'name': backgroundTrack!.name,
            'sourcePath': backgroundTrack!.sourcePath,
            'volume': backgroundTrack!.volume,
            'sourceDuration': backgroundTrack!.sourceDuration,
          },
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
        },
    ],
    'cues': [
      for (final c in cues)
        {'id': c.id, 'start': c.start, 'end': c.end, 'text': c.text},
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
    if (rawClips is! List || rawClips.isEmpty) {
      throw const FormatException('Project has no clips.');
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
      selectedIndex: map['selectedIndex'] is num
          ? (map['selectedIndex']! as num).toInt().clamp(0, clips.length - 1)
          : 0,
      backgroundTrack: _decodeTrack(map['backgroundTrack']),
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
