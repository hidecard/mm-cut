/// Silence auto-cut: detect silent parts with FFmpeg `silencedetect`,
/// suggest keeping only the non-silent parts, and apply by splitting
/// the clip into trimmed pieces (silent parts removed).
///
/// Honest scope: detection is a loudness threshold (`noise=-35dB`
/// default), not speech recognition — quiet speech below the
/// threshold counts as silence. The UI shows the suggestion and
/// only applies on the user's tap; undo restores the original clip.
/// Nothing is detected without a real FFmpeg run.
library;

import 'export_executor.dart';
import 'models.dart';

/// One silent range, in seconds (source time unless noted).
class SilenceRange {
  const SilenceRange(this.start, this.end);

  final double start;
  final double end;

  double get duration => end > start ? end - start : 0;

  @override
  String toString() =>
      'SilenceRange(${start.toStringAsFixed(3)}..${end.toStringAsFixed(3)})';
}

/// FFmpeg arguments for `silencedetect` over a clip's trim window.
///
/// Input seeking (`-ss` before `-i`) makes the reported timestamps
/// relative to [trimStart]; add [trimStart] to get source times
/// (verified against real FFmpeg output).
List<String> silenceDetectArgs({
  required String inputPath,
  required double trimStart,
  required double trimEnd,
  double noiseDb = -35,
  double minDuration = 0.5,
}) {
  final start = trimStart.isFinite && trimStart > 0 ? trimStart : 0.0;
  final end = trimEnd.isFinite && trimEnd > start ? trimEnd : start + 0.1;
  final noise = noiseDb.isFinite ? noiseDb.clamp(-80.0, 0.0) : -35.0;
  final min = minDuration.isFinite ? minDuration.clamp(0.05, 30.0) : 0.5;
  return [
    '-hide_banner',
    '-ss',
    start.toStringAsFixed(3),
    '-to',
    end.toStringAsFixed(3),
    '-i',
    inputPath,
    '-vn',
    '-af',
    'silencedetect=noise=${noise.toStringAsFixed(1)}dB:'
        'd=${min.toStringAsFixed(3)}',
    '-f',
    'null',
    '-',
  ];
}

/// Parse `silencedetect` stderr into ranges (relative to the seek
/// point, matching [silenceDetectArgs]).
///
/// Lines look like:
/// `[silencedetect @ 0x..] silence_start: 0.499955`
/// `[silencedetect @ 0x..] silence_end: 2.500045 | silence_duration: 2.000091`
///
/// A trailing `silence_start` with no end (silence running to EOF on
/// some FFmpeg versions) is closed at [totalDuration] when given,
/// dropped otherwise — never guessed. Overlapping/adjacent ranges
/// are merged; invalid and zero-length ranges are dropped.
List<SilenceRange> parseSilencedetect(
  String stderrText, {
  double? totalDuration,
}) {
  final startRe = RegExp(r'silence_start:\s*([0-9]+(?:\.[0-9]+)?)');
  final endRe = RegExp(r'silence_end:\s*([0-9]+(?:\.[0-9]+)?)');
  final ranges = <SilenceRange>[];
  double? openStart;
  for (final line in stderrText.split('\n')) {
    final startMatch = startRe.firstMatch(line);
    if (startMatch != null) {
      openStart = double.tryParse(startMatch.group(1)!);
      continue;
    }
    final endMatch = endRe.firstMatch(line);
    if (endMatch != null && openStart != null) {
      final end = double.tryParse(endMatch.group(1)!);
      if (end != null && end > openStart) {
        ranges.add(SilenceRange(openStart, end));
      }
      openStart = null;
    }
  }
  if (openStart != null &&
      totalDuration != null &&
      totalDuration.isFinite &&
      totalDuration > openStart) {
    ranges.add(SilenceRange(openStart, totalDuration));
  }
  ranges.sort((a, b) => a.start.compareTo(b.start));
  final merged = <SilenceRange>[];
  for (final range in ranges) {
    if (merged.isNotEmpty && range.start <= merged.last.end + 0.001) {
      final last = merged.removeLast();
      merged.add(
        SilenceRange(last.start, range.end > last.end ? range.end : last.end),
      );
    } else {
      merged.add(range);
    }
  }
  return merged;
}

/// Non-silent keep ranges inside `[windowStart, windowEnd]` (source
/// seconds), given [silences] in source seconds.
///
/// [pad] seconds of silence are kept on each side of a cut so words
/// are not clipped; keeps shorter than [minKeep] are dropped (a
/// click between two silences is not worth a clip). Returns an
/// empty list when the whole window is silent.
List<({double start, double end})> silenceKeepRanges(
  List<SilenceRange> silences, {
  required double windowStart,
  required double windowEnd,
  double pad = 0.15,
  double minKeep = 0.3,
}) {
  if (!windowStart.isFinite ||
      !windowEnd.isFinite ||
      windowEnd <= windowStart) {
    return const [];
  }
  final cleanPad = pad.isFinite ? pad.clamp(0.0, 2.0).toDouble() : 0.15;
  final cleanMinKeep = minKeep.isFinite
      ? minKeep.clamp(0.05, 10.0).toDouble()
      : 0.3;
  // Clamp silences to the window, shrink by pad (keep pad of it).
  final cuts = <SilenceRange>[];
  for (final s in silences) {
    if (!s.start.isFinite || !s.end.isFinite) continue;
    final start = (s.start + cleanPad).clamp(windowStart, windowEnd);
    final end = (s.end - cleanPad).clamp(windowStart, windowEnd);
    if (end > start) cuts.add(SilenceRange(start.toDouble(), end.toDouble()));
  }
  cuts.sort((a, b) => a.start.compareTo(b.start));
  final keeps = <({double start, double end})>[];
  var cursor = windowStart;
  for (final cut in cuts) {
    if (cut.start > cursor) keeps.add((start: cursor, end: cut.start));
    if (cut.end > cursor) cursor = cut.end;
  }
  if (cursor < windowEnd) keeps.add((start: cursor, end: windowEnd));
  return [
    for (final keep in keeps)
      if (keep.end - keep.start >= cleanMinKeep) keep,
  ];
}

/// Result of applying a silence cut to one clip.
class SilenceCutResult {
  const SilenceCutResult({
    required this.clips,
    required this.removedSeconds,
    required this.removedParts,
  });

  /// Replacement clips (the original single clip when nothing was
  /// cut — e.g. no silence, or the whole clip is silent).
  final List<Clip> clips;

  /// Timeline seconds removed (source seconds / speed).
  final double removedSeconds;

  /// Number of silent ranges actually removed.
  final int removedParts;

  bool get changed => removedParts > 0;
}

/// Split [clip] into its non-silent pieces. [silences] are in
/// source seconds. Image/frozen clips and all-silent clips are
/// returned unchanged (honest no-op, [SilenceCutResult.changed]
/// false) rather than deleting the user's clip.
SilenceCutResult applySilenceCut(
  Clip clip,
  List<SilenceRange> silences, {
  required Set<String> existingIds,
  double pad = 0.15,
  double minKeep = 0.3,
}) {
  SilenceCutResult unchanged() =>
      SilenceCutResult(clips: [clip], removedSeconds: 0, removedParts: 0);
  if (clip.isImage || clip.isFrozen || silences.isEmpty) return unchanged();
  final keeps = silenceKeepRanges(
    silences,
    windowStart: clip.trimStart,
    windowEnd: clip.trimEnd,
    pad: pad,
    minKeep: minKeep,
  );
  if (keeps.isEmpty) return unchanged();
  final keptSource = keeps.fold(0.0, (sum, k) => sum + (k.end - k.start));
  final removedSource = clip.sourceWindow - keptSource;
  // Nothing meaningful removed (silence only inside the pad).
  if (removedSource < 0.05) return unchanged();
  final used = {...existingIds};
  final pieces = <Clip>[];
  for (var i = 0; i < keeps.length; i++) {
    final keep = keeps[i];
    if (i == 0) {
      pieces.add(clip.copyWith(trimStart: keep.start, trimEnd: keep.end));
      continue;
    }
    var id = '${clip.id}-s$i';
    var n = 2;
    while (used.contains(id)) {
      id = '${clip.id}-s$i-${n++}';
    }
    used.add(id);
    pieces.add(
      clip.copyWith(
        id: id,
        name: '${clip.name} (part ${i + 1})',
        trimStart: keep.start,
        trimEnd: keep.end,
        transitionIn: TransitionType.none,
      ),
    );
  }
  return SilenceCutResult(
    clips: pieces,
    removedSeconds: removedSource / clip.effectiveSpeed,
    removedParts: keeps.length == 1
        ? (keeps.first.start > clip.trimStart || keeps.first.end < clip.trimEnd
              ? 1
              : 0)
        : keeps.length -
              1 +
              (keeps.first.start > clip.trimStart ? 1 : 0) +
              (keeps.last.end < clip.trimEnd ? 1 : 0),
  );
}

/// Runs silence detection for a clip. Implementations must run real
/// FFmpeg or report unavailable — never invent ranges.
abstract class SilenceDetector {
  bool get isAvailable;
  String get statusLabel;

  /// Silent ranges in **source seconds** for [clip]'s trim window.
  Future<List<SilenceRange>> detect(
    Clip clip, {
    double noiseDb = -35,
    double minDuration = 0.5,
  });
}

class UnavailableSilenceDetector implements SilenceDetector {
  const UnavailableSilenceDetector(this.reason);

  final String reason;

  @override
  bool get isAvailable => false;

  @override
  String get statusLabel => reason;

  @override
  Future<List<SilenceRange>> detect(
    Clip clip, {
    double noiseDb = -35,
    double minDuration = 0.5,
  }) async => throw StateError(reason);
}

/// Real detector: runs located FFmpeg `silencedetect` and parses
/// its stderr. Non-zero exit is an honest error with FFmpeg's tail.
class ProcessSilenceDetector implements SilenceDetector {
  const ProcessSilenceDetector({
    required this.ffmpegPath,
    required this.starter,
  });

  final String ffmpegPath;
  final ProcessStarter starter;

  @override
  bool get isAvailable => true;

  @override
  String get statusLabel => 'FFmpeg silencedetect ($ffmpegPath)';

  @override
  Future<List<SilenceRange>> detect(
    Clip clip, {
    double noiseDb = -35,
    double minDuration = 0.5,
  }) async {
    if (clip.isDemo || clip.isImage) {
      throw StateError(
        'Silence detection needs a real video/audio file — '
        'demo and photo clips have no audio to analyse.',
      );
    }
    if (!clip.hasAudio) {
      throw StateError(
        'This clip has no audio stream (probed at import), '
        'so there is no silence to detect.',
      );
    }
    final handle = await starter(
      ffmpegPath,
      silenceDetectArgs(
        inputPath: clip.sourcePath,
        trimStart: clip.trimStart,
        trimEnd: clip.trimEnd,
        noiseDb: noiseDb,
        minDuration: minDuration,
      ),
    );
    final stderr = StringBuffer();
    final stderrDone = handle.stderrLines
        .listen(stderr.writeln)
        .asFuture<void>();
    final stdoutDone = handle.stdoutLines.drain<void>();
    final exit = await handle.exitCode;
    await Future.wait([stderrDone, stdoutDone]);
    if (exit != 0) {
      final tail = stderr
          .toString()
          .trim()
          .split('\n')
          .reversed
          .take(3)
          .toList()
          .reversed
          .join('\n');
      throw StateError('FFmpeg silencedetect failed (exit $exit): $tail');
    }
    final relative = parseSilencedetect(
      stderr.toString(),
      totalDuration: clip.sourceWindow,
    );
    // Timestamps are relative to the -ss seek point (trim start).
    return [
      for (final range in relative)
        SilenceRange(range.start + clip.trimStart, range.end + clip.trimStart),
    ];
  }
}
