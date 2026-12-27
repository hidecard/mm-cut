/// Pure FFmpeg/ffprobe helpers: progress parsing, ffprobe JSON parsing,
/// binary candidate resolution, thumbnail/waveform command builders.
///
/// Everything here is platform-independent (no dart:io) so it runs and
/// is unit-tested on web too. Actual process execution lives in
/// `ffmpeg_export_executor_io.dart`.
library;

import 'dart:convert';

/// One parsed FFmpeg progress sample.
class FfmpegProgressSample {
  const FfmpegProgressSample({
    required this.outTimeSeconds,
    this.frame,
    this.speed,
    this.ended = false,
  });

  /// Encoded output position in seconds (real, from FFmpeg).
  final double outTimeSeconds;
  final int? frame;

  /// Encoding speed multiplier (e.g. 2.5 = 2.5x realtime), when reported.
  final double? speed;

  /// True when FFmpeg reported `progress=end`.
  final bool ended;

  /// Fraction of [totalSeconds] encoded, clamped 0..1. Null when the
  /// total is unknown — progress is then shown as elapsed time only,
  /// never as a fabricated percentage.
  double? fractionOf(double? totalSeconds) {
    if (totalSeconds == null || !totalSeconds.isFinite || totalSeconds <= 0) {
      return null;
    }
    return (outTimeSeconds / totalSeconds).clamp(0.0, 1.0).toDouble();
  }
}

/// Incremental parser for `ffmpeg -progress pipe:1` output.
///
/// FFmpeg emits blocks of `key=value` lines terminated by
/// `progress=continue` or `progress=end`. Note the historical quirk:
/// `out_time_ms` is actually in **microseconds**, same as `out_time_us`.
class FfmpegProgressParser {
  int? _frame;
  double? _speed;
  double? _outTimeSeconds;

  /// Feed one stdout line; returns a sample when a block completes.
  FfmpegProgressSample? addLine(String line) {
    final eq = line.indexOf('=');
    if (eq <= 0) return null;
    final key = line.substring(0, eq).trim();
    final value = line.substring(eq + 1).trim();
    switch (key) {
      case 'frame':
        _frame = int.tryParse(value);
      case 'speed':
        // e.g. "2.5x" or "N/A"
        _speed = double.tryParse(value.replaceAll('x', ''));
      case 'out_time_us':
      case 'out_time_ms': // microseconds despite the name
        final us = int.tryParse(value);
        if (us != null && us >= 0) _outTimeSeconds = us / 1000000.0;
      case 'out_time':
        _outTimeSeconds = parseFfmpegTimestamp(value) ?? _outTimeSeconds;
      case 'progress':
        final sample = FfmpegProgressSample(
          outTimeSeconds: _outTimeSeconds ?? 0,
          frame: _frame,
          speed: _speed,
          ended: value == 'end',
        );
        _frame = null;
        _speed = null;
        return sample;
    }
    return null;
  }
}

/// Parse an FFmpeg `HH:MM:SS.micro` timestamp into seconds.
double? parseFfmpegTimestamp(String value) {
  final match = RegExp(
    r'^(\d+):(\d{2}):(\d{2})(?:\.(\d+))?$',
  ).firstMatch(value.trim());
  if (match == null) return null;
  final h = int.parse(match.group(1)!);
  final m = int.parse(match.group(2)!);
  final s = int.parse(match.group(3)!);
  final frac = match.group(4);
  final micros = frac == null
      ? 0
      : int.parse(frac.padRight(6, '0').substring(0, 6));
  return h * 3600 + m * 60 + s + micros / 1000000.0;
}

/// Fallback progress from an FFmpeg stderr status line
/// (`frame=  123 fps= 30 ... time=00:00:04.12 bitrate=...`).
/// Returns encoded seconds, or null when the line has no `time=`.
double? parseFfmpegStderrTime(String line) {
  final match = RegExp(r'time=(\d+:\d{2}:\d{2}(?:\.\d+)?)').firstMatch(line);
  if (match == null) return null;
  return parseFfmpegTimestamp(match.group(1)!);
}

/// Parsed ffprobe result (only fields Mm Cut uses).
class FfprobeInfo {
  const FfprobeInfo({
    this.durationSeconds,
    this.hasVideo = false,
    this.hasAudio = false,
    this.width,
    this.height,
    this.formatName,
  });

  final double? durationSeconds;
  final bool hasVideo;
  final bool hasAudio;
  final int? width;
  final int? height;
  final String? formatName;
}

/// Parse `ffprobe -show_format -show_streams -of json` output.
/// Returns null on malformed JSON; duration is null when ffprobe does
/// not report a real positive duration (never guessed).
FfprobeInfo? parseFfprobeJson(String jsonText) {
  Object? decoded;
  try {
    decoded = jsonDecode(jsonText);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  double? duration;
  String? formatName;
  final format = decoded['format'];
  if (format is Map) {
    formatName = format['format_name']?.toString();
    duration = _positiveDouble(format['duration']);
  }
  var hasVideo = false;
  var hasAudio = false;
  int? width;
  int? height;
  final streams = decoded['streams'];
  if (streams is List) {
    for (final stream in streams) {
      if (stream is! Map) continue;
      final type = stream['codec_type']?.toString();
      if (type == 'video') {
        hasVideo = true;
        width ??= _positiveInt(stream['width']);
        height ??= _positiveInt(stream['height']);
      } else if (type == 'audio') {
        hasAudio = true;
      }
      // Some containers only carry duration on streams.
      duration ??= _positiveDouble(stream['duration']);
    }
  }
  return FfprobeInfo(
    durationSeconds: duration,
    hasVideo: hasVideo,
    hasAudio: hasAudio,
    width: width,
    height: height,
    formatName: formatName,
  );
}

double? _positiveDouble(Object? value) {
  final parsed = value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '');
  if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
  return parsed;
}

int? _positiveInt(Object? value) {
  final parsed = value is num
      ? value.toInt()
      : int.tryParse(value?.toString() ?? '');
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

/// ffprobe arguments for duration/stream probing (JSON on stdout).
List<String> ffprobeArgs(String inputPath) => [
  '-v',
  'error',
  '-show_format',
  '-show_streams',
  '-of',
  'json',
  inputPath,
];

/// Ordered candidate paths for an FFmpeg-family binary ([name] is
/// `ffmpeg` or `ffprobe`). Search order:
/// 1. explicit user-configured path ([userPath])
/// 2. environment override ([envPath], e.g. `MM_CUT_FFMPEG`)
/// 3. bundled sidecar next to the app executable
///    (`<exeDir>/ffmpeg/<name>`, `<exeDir>/<name>`)
/// 4. each directory on PATH
///
/// Pure path math; existence checks happen in the IO locator.
List<String> ffmpegCandidatePaths({
  required String name,
  required bool isWindows,
  String? userPath,
  String? envPath,
  String? executableDir,
  String? pathEnv,
}) {
  final exe = isWindows && !name.toLowerCase().endsWith('.exe')
      ? '$name.exe'
      : name;
  final sep = isWindows ? '\\' : '/';
  String join(String dir, String file) =>
      dir.endsWith(sep) || dir.endsWith('/') ? '$dir$file' : '$dir$sep$file';

  final candidates = <String>[];
  void add(String? path) {
    if (path != null && path.trim().isNotEmpty && !candidates.contains(path)) {
      candidates.add(path);
    }
  }

  add(userPath);
  add(envPath);
  if (executableDir != null && executableDir.isNotEmpty) {
    add(join(join(executableDir, 'ffmpeg'), exe));
    add(join(executableDir, exe));
  }
  if (pathEnv != null) {
    for (final dir in pathEnv.split(isWindows ? ';' : ':')) {
      if (dir.trim().isNotEmpty) add(join(dir.trim(), exe));
    }
  }
  return candidates;
}

/// Honest, actionable message when no FFmpeg binary can be found.
String ffmpegNotFoundMessage(String name) =>
    '$name was not found. Mm Cut does not bundle an FFmpeg binary yet '
    '(licensing/build choice documented in docs/building.md). Install '
    'FFmpeg from https://ffmpeg.org/download.html and make sure it is on '
    'your PATH, or set the MM_CUT_${name.toUpperCase()} environment '
    'variable to the binary path. Export cannot run without it — '
    'nothing was exported.';

/// Arguments to extract one thumbnail frame at [atSeconds].
/// Fast seek before `-i`; scaled to [width] keeping aspect, even height.
List<String> ffmpegThumbnailArgs({
  required String inputPath,
  required double atSeconds,
  required String outputPath,
  int width = 320,
}) {
  final at = atSeconds.isFinite && atSeconds > 0 ? atSeconds : 0.0;
  final w = width < 16 ? 16 : width;
  return [
    '-y',
    '-ss',
    at.toStringAsFixed(3),
    '-i',
    inputPath,
    '-frames:v',
    '1',
    '-vf',
    'scale=$w:-2',
    outputPath,
  ];
}

/// Arguments to render an audio waveform image (`showwavespic`).
List<String> ffmpegWaveformArgs({
  required String inputPath,
  required String outputPath,
  int width = 1200,
  int height = 240,
}) {
  final w = width < 64 ? 64 : width;
  final h = height < 32 ? 32 : height;
  return [
    '-y',
    '-i',
    inputPath,
    '-filter_complex',
    'aformat=channel_layouts=mono,showwavespic=s=${w}x$h:colors=0x0E7C66',
    '-frames:v',
    '1',
    outputPath,
  ];
}

/// Parse `ffmpeg -encoders` output into encoder names.
Set<String> parseFfmpegEncoders(String output) {
  final names = <String>{};
  for (final line in output.split('\n')) {
    final m = RegExp(r'^\s*[VAS.][A-Z.]{5}\s+(\S+)').firstMatch(line);
    if (m != null) names.add(m.group(1)!);
  }
  return names;
}

/// Adapt export args to the encoders the located FFmpeg actually has.
/// Bundled LGPL builds (BtbN `lgpl` variant) lack libx264 (GPL-only);
/// fall back to libopenh264 when present, else the native `mpeg4`
/// encoder (bitrate args already in the plan still apply; quality per
/// bit is lower — documented trade-off). No-op when libx264 exists or
/// the plan does not use it.
List<String> adaptArgsForEncoders(List<String> args, Set<String> encoders) {
  if (encoders.contains('libx264') || !args.contains('libx264')) {
    return List.of(args);
  }
  final replacement = encoders.contains('libopenh264')
      ? 'libopenh264'
      : 'mpeg4';
  return [for (final a in args) a == 'libx264' ? replacement : a];
}

/// Parse `ffmpeg -filters` output into filter names.
Set<String> parseFfmpegFilters(String output) {
  final names = <String>{};
  for (final line in output.split('\n')) {
    final m = RegExp(r'^\s*[TS.]{2}\s+(\S+)\s+\S+->').firstMatch(line);
    if (m != null) names.add(m.group(1)!);
  }
  return names;
}

/// Split a filtergraph on [sep] outside single quotes, honoring
/// backslash escapes (drawtext text escapes `,`/`;`/`'`).
List<String> _splitGraph(String graph, String sep) {
  final parts = <String>[];
  final buf = StringBuffer();
  var quoted = false;
  for (var i = 0; i < graph.length; i++) {
    final ch = graph[i];
    if (ch == r'\' && i + 1 < graph.length) {
      buf.write(ch);
      buf.write(graph[++i]);
      continue;
    }
    if (ch == "'") quoted = !quoted;
    if (ch == sep && !quoted) {
      parts.add(buf.toString());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  parts.add(buf.toString());
  return parts;
}

/// Adapt export args to the filters the located FFmpeg actually has.
///
/// The bundled Android FFmpeg is a plain LGPL build: no libfreetype
/// (so no `drawtext` text/sticker overlays) and no libass (so no
/// `subtitles` caption burn-in). Rather than failing the whole
/// export, those filter steps are dropped and reported in
/// `dropped` so the UI can warn honestly. Everything else
/// (scale/crop/pad/xfade/amix/afftdn/zoompan/geq/chromakey/
/// despill/overlay/equalizer/loudnorm/…) is a core FFmpeg filter
/// present in the plain LGPL build and is never stripped.
({List<String> args, Set<String> dropped}) adaptArgsForFilters(
  List<String> args,
  Set<String> filters,
) {
  const optional = ['drawtext', 'subtitles'];
  final missing = optional.where((f) => !filters.contains(f)).toSet();
  if (missing.isEmpty) return (args: List.of(args), dropped: const {});
  final dropped = <String>{};

  String adaptGraph(String graph) {
    final chains = <String>[];
    for (final chain in _splitGraph(graph, ';')) {
      final segments = _splitGraph(chain, ',');
      final kept = <String>[];
      for (final seg in segments) {
        // Strip leading [labels] to find the filter name.
        final body = seg.replaceFirst(RegExp(r'^(\[[^\]]*\])+'), '');
        final name = body.split(RegExp(r'[=:]')).first.trim();
        if (missing.contains(name)) {
          dropped.add(name);
          // Keep input labels, drop the filter itself.
          final labels = RegExp(r'^(\[[^\]]*\])+').firstMatch(seg)?.group(0);
          final tail = RegExp(r'(\[[^\]]*\])+$').firstMatch(seg)?.group(0);
          if (labels != null || tail != null) {
            kept.add('${labels ?? ''}null${tail ?? ''}');
          }
        } else {
          kept.add(seg);
        }
      }
      var joined = kept.join(',');
      // Chain that was only a dropped filter: [in]null[out] or
      // labels-only -> insert null between label groups.
      joined = joined.replaceAllMapped(
        RegExp(r'(\])(\[)'),
        (m) => '${m.group(1)}null${m.group(2)}',
      );
      if (joined.trim().isEmpty) joined = 'null';
      chains.add(joined);
    }
    return chains.join(';');
  }

  final out = <String>[];
  for (var i = 0; i < args.length; i++) {
    out.add(args[i]);
    if ((args[i] == '-filter_complex' || args[i] == '-vf') &&
        i + 1 < args.length) {
      out.add(adaptGraph(args[++i]));
    }
  }
  return (args: out, dropped: dropped);
}
