import 'models.dart';

/// The editor-core operations the UI needs.
///
/// [LocalCoreService] is the synchronous Dart implementation used for
/// hot paths and as fallback when the Rust native library is not linked.
/// Async calls route through `BridgeCoreService`
/// (`lib/core/bridge_core_service.dart`) to the Rust crate in
/// `rust_core/` when it is linked. Logic is identical on both sides and
/// covered by tests in Dart and Rust (`cargo test`).
abstract class CoreService {
  double totalDuration(List<Clip> clips);

  /// Index of the clip under timeline time [t], or -1 when past the end.
  int clipIndexAt(List<Clip> clips, double t);

  /// Split the clip under [t] into two clips. Returns the new list, or the
  /// original list unchanged when [t] is on a boundary / out of range.
  List<Clip> splitAt(List<Clip> clips, double t);

  /// Clamp a trim window so start < end and both stay inside the source.
  ({double start, double end}) clampTrim(Clip clip, double start, double end);

  String captionsToSrt(List<CaptionCue> cues);

  /// FFmpeg argument list (as data, not executed) for exporting [clips]
  /// with [settings]. Stage 2 runs this with a bundled FFmpeg.
  List<String> exportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath,
  );
}

class LocalCoreService implements CoreService {
  const LocalCoreService();

  @override
  double totalDuration(List<Clip> clips) =>
      clips.fold(0.0, (sum, c) => sum + c.duration);

  @override
  int clipIndexAt(List<Clip> clips, double t) {
    if (!t.isFinite || t < 0) return -1;
    var acc = 0.0;
    for (var i = 0; i < clips.length; i++) {
      final d = clips[i].duration;
      if (d > 0 && t < acc + d) return i;
      acc += d;
    }
    return -1;
  }

  @override
  List<Clip> splitAt(List<Clip> clips, double t) {
    final index = clipIndexAt(clips, t);
    if (index < 0) return clips;
    var acc = 0.0;
    for (var i = 0; i < index; i++) {
      acc += clips[i].duration;
    }
    final clip = clips[index];
    final offset = t - acc; // seconds into the trimmed clip
    if (offset <= 0.01 || offset >= clip.duration - 0.01) return clips;
    final cut = clip.trimStart + offset;
    final left = clip.copyWith(trimEnd: cut);
    // Unique id even when splitting the left half of an earlier split
    // (where '${clip.id}-b' would collide with the existing right half).
    final existing = clips.map((c) => c.id).toSet();
    var newId = '${clip.id}-b';
    var n = 2;
    while (existing.contains(newId)) {
      newId = '${clip.id}-b${n++}';
    }
    final right = clip.copyWith(
      id: newId,
      name: clip.name.endsWith('(2)') ? clip.name : '${clip.name} (2)',
      trimStart: cut,
    );
    return [
      ...clips.sublist(0, index),
      left,
      right,
      ...clips.sublist(index + 1),
    ];
  }

  @override
  ({double start, double end}) clampTrim(Clip clip, double start, double end) {
    final max = clip.sourceDuration.isFinite && clip.sourceDuration > 0
        ? clip.sourceDuration
        : 0.0;
    if (max == 0) return (start: 0, end: 0);
    var s = (start.isFinite ? start : 0.0).clamp(0.0, max).toDouble();
    var e = (end.isFinite ? end : max).clamp(0.0, max).toDouble();
    if (e - s < 0.1) {
      e = (s + 0.1 + 1e-9).clamp(0.0, max).toDouble();
      if (e - s < 0.1) s = (e - 0.1 - 1e-9).clamp(0.0, max).toDouble();
    }
    return (start: s, end: e);
  }

  String _srtTime(double seconds) {
    final clean = seconds.isFinite && seconds > 0 ? seconds : 0.0;
    final ms = (clean * 1000).round();
    final h = ms ~/ 3600000;
    final m = (ms % 3600000) ~/ 60000;
    final s = (ms % 60000) ~/ 1000;
    final milli = ms % 1000;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(h)}:${two(m)}:${two(s)},${milli.toString().padLeft(3, '0')}';
  }

  @override
  String captionsToSrt(List<CaptionCue> cues) {
    // Normalize: drop empty cues, clamp times to >= 0, guarantee end > start,
    // and collapse blank lines inside text (a blank line would terminate the
    // SRT cue early and corrupt every following cue).
    final normalized = <({double start, double end, String text})>[];
    for (final cue in cues) {
      if (cue.text.trim().isEmpty) continue;
      final start = cue.start.isFinite && cue.start > 0 ? cue.start : 0.0;
      final end = cue.end.isFinite && cue.end > start ? cue.end : start + 0.5;
      normalized.add((
        start: start,
        end: end,
        text: cue.text
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n')
            .trim()
            .replaceAll(RegExp(r'\n\s*\n+'), '\n'),
      ));
    }
    normalized.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.end.compareTo(b.end);
    });
    final buf = StringBuffer();
    for (var i = 0; i < normalized.length; i++) {
      final cue = normalized[i];
      buf
        ..writeln(i + 1)
        ..writeln('${_srtTime(cue.start)} --> ${_srtTime(cue.end)}')
        ..writeln(cue.text)
        ..writeln();
    }
    return buf.toString();
  }

  @override
  List<String> exportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath,
  ) {
    if (clips.isEmpty) {
      throw ArgumentError('exportPlan needs at least one clip');
    }
    if (outputPath.trim().isEmpty) {
      throw ArgumentError('exportPlan needs an output path');
    }
    // libx264 + yuv420p requires even dimensions; clamp fps/bitrate sane.
    int even(int v) => v < 2 ? 2 : (v.isOdd ? v - 1 : v);
    final width = even(settings.width);
    final height = even(settings.height);
    final fps = settings.fps.clamp(1, 120);
    final bitrate = settings.videoBitrateKbps < 100
        ? 100
        : settings.videoBitrateKbps;
    String scaleChain() =>
        'scale=$width:$height:force_original_aspect_ratio=decrease'
        ':force_divisible_by=2,'
        'pad=$width:$height:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=$fps,'
        'format=yuv420p,setpts=PTS-STARTPTS';

    final args = <String>['ffmpeg', '-y'];
    for (final clip in clips) {
      final start = clip.trimStart.isFinite && clip.trimStart > 0
          ? clip.trimStart
          : 0.0;
      final end = clip.trimEnd.isFinite && clip.trimEnd > start
          ? clip.trimEnd
          : start + 0.1;
      args.addAll([
        '-ss',
        start.toStringAsFixed(3),
        '-to',
        end.toStringAsFixed(3),
        '-i',
        clip.sourcePath,
      ]);
    }
    if (clips.length > 1) {
      // Normalize every input to the same size/fps/SAR and audio format
      // BEFORE concat (concat rejects mismatched streams), and keep all
      // filtering inside filter_complex: FFmpeg refuses -vf together with
      // -filter_complex on the same stream. Assumes each clip has an audio
      // stream; stage-2 probing will insert silence for silent clips.
      final chains = <String>[];
      for (var i = 0; i < clips.length; i++) {
        chains.add('[$i:v]${scaleChain()}[v$i]');
        chains.add(
          '[$i:a]aresample=48000:async=1:first_pts=0,'
          'aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,'
          'asetpts=PTS-STARTPTS[a$i]',
        );
      }
      final inputs = List.generate(clips.length, (i) => '[v$i][a$i]').join();
      chains.add('${inputs}concat=n=${clips.length}:v=1:a=1[v][a]');
      args.addAll([
        '-filter_complex',
        chains.join(';'),
        '-map',
        '[v]',
        '-map',
        '[a]',
      ]);
    } else {
      args.addAll(['-vf', scaleChain(), '-map', '0:v:0', '-map', '0:a?']);
    }
    args.addAll([
      '-c:v',
      'libx264',
      '-b:v',
      '${bitrate}k',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-movflags',
      '+faststart',
      outputPath,
    ]);
    return args;
  }
}
