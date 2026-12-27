import 'models.dart';

String _kfNum(double v) {
  var s = v.toStringAsFixed(4);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }
  return s.isEmpty || s == '-0' ? '0' : s;
}

/// Piecewise-linear FFmpeg expression for one keyframed property,
/// in time variable [timeVar] (`t` for scale/crop, `T` for geq).
/// Commas are escaped for the filtergraph. Holds the first/last
/// value outside the keyframed range, mirroring [keyframeAt].
String keyframeExpr(
  List<Keyframe> keyframes,
  double Function(Keyframe) pick, {
  String timeVar = 't',
}) {
  final ks = sortedKeyframes(keyframes);
  if (ks.isEmpty) return '0';
  if (ks.length == 1) return _kfNum(pick(ks.single));
  var expr = _kfNum(pick(ks.last));
  for (var i = ks.length - 2; i >= 0; i--) {
    final a = ks[i];
    final b = ks[i + 1];
    final span = b.time - a.time;
    // Eased fraction f=(t-a)/span, same polynomial as Dart apply().
    final f = span <= 0
        ? '0'
        : '(($timeVar-${_kfNum(a.time)})/${_kfNum(span)})';
    final eased = switch (a.easing) {
      KeyframeEasing.linear => f,
      KeyframeEasing.easeIn => '($f*$f)',
      KeyframeEasing.easeOut => '(1-(1-$f)*(1-$f))',
      KeyframeEasing.easeInOut =>
        'if(lt($f\\,0.5)\\,2*$f*$f\\,1-2*(1-$f)*(1-$f))',
      KeyframeEasing.smooth => '($f*$f*(3-2*$f))',
    };
    final segment = '${_kfNum(pick(a))}+${_kfNum(pick(b) - pick(a))}*$eased';
    expr = 'if(lt($timeVar\\,${_kfNum(b.time)})\\,$segment\\,$expr)';
  }
  return 'if(lt($timeVar\\,${_kfNum(ks.first.time)})\\,'
      '${_kfNum(pick(ks.first))}\\,$expr)';
}

/// FFmpeg filter chain (trailing comma) rendering [clip] keyframes
/// on a [width]x[height] frame, or '' when there are none / all
/// identity. Scale+position: pad to an oversized black canvas,
/// `scale(eval=frame)` by the animated factor, then animated
/// `crop` back to frame size (positive offset moves the image
/// right/down, so the crop window moves the other way; extreme
/// offset+shrink combinations clamp at the canvas edge). Opacity
/// over black: constant via `colorchannelmixer`, varying via
/// `geq` per-pixel multiply (exact but slower — only emitted when
/// opacity actually varies below 1).
String keyframeFilterChain(Clip clip, int width, int height) {
  final ks = sortedKeyframes(clip.keyframes);
  if (ks.isEmpty || ks.every((k) => k.isIdentity)) return '';
  final buf = StringBuffer();
  final needsTransform = ks.any(
    (k) => k.scale != 1 || k.offsetX != 0 || k.offsetY != 0,
  );
  if (needsTransform) {
    final minScale = ks.map((k) => k.scale).reduce((a, b) => a < b ? a : b);
    final maxOffset = ks
        .map(
          (k) => k.offsetX.abs() > k.offsetY.abs()
              ? k.offsetX.abs()
              : k.offsetY.abs(),
        )
        .reduce((a, b) => a > b ? a : b);
    var factor = ((1 + 2 * maxOffset) / minScale).ceil() + 1;
    if (factor < 3) factor = 3;
    if (factor > 7) factor = 7;
    final scale = keyframeExpr(ks, (k) => k.scale);
    final ox = keyframeExpr(ks, (k) => k.offsetX);
    final oy = keyframeExpr(ks, (k) => k.offsetY);
    buf.write(
      'pad=${width * factor}:${height * factor}:(ow-iw)/2:(oh-ih)/2:black,'
      "scale=w='trunc(iw*($scale)/2)*2':h='trunc(ih*($scale)/2)*2':eval=frame,"
      "crop=$width:$height:"
      "x='min(max((in_w-$width)/2-($ox)*$width\\,0)\\,in_w-$width)':"
      "y='min(max((in_h-$height)/2-($oy)*$height\\,0)\\,in_h-$height)',",
    );
  }
  final opacities = ks.map((k) => k.opacity).toSet();
  if (opacities.any((o) => o < 1)) {
    if (opacities.length == 1) {
      final c = _kfNum(opacities.single);
      buf.write('colorchannelmixer=rr=$c:gg=$c:bb=$c,');
    } else {
      final o = keyframeExpr(ks, (k) => k.opacity, timeVar: 'T');
      buf.write(
        'format=rgb24,'
        "geq=r='r(X\\,Y)*($o)':g='g(X\\,Y)*($o)':b='b(X\\,Y)*($o)',",
      );
    }
  }
  return buf.toString();
}

/// Parse SubRip (.srt) text into caption cues. Pure Dart, tolerant
/// of real-world files: UTF-8 BOM, CRLF/CR line endings, optional
/// cue numbers, comma or dot milliseconds, `MM:SS,mmm` without
/// hours, multi-line text, and simple HTML/ASS tags (stripped).
/// Blocks without a valid timing line or with empty text are
/// skipped (never invented); `end <= start` is fixed to
/// `start + 0.5s`; cues come back sorted by start time with fresh
/// ids (`<idPrefix>-1`, ...). Empty/invalid input returns [].
List<CaptionCue> parseSrt(String text, {String idPrefix = 'srt'}) {
  var clean = text;
  if (clean.startsWith('\uFEFF')) clean = clean.substring(1);
  clean = clean.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  double? parseTime(String raw) {
    final m = RegExp(
      r'^(?:(\d+):)?(\d{1,2}):(\d{1,2})(?:[,.](\d{1,3}))?$',
    ).firstMatch(raw.trim());
    if (m == null) return null;
    final h = int.tryParse(m.group(1) ?? '0') ?? 0;
    final min = int.parse(m.group(2)!);
    final sec = int.parse(m.group(3)!);
    if (min >= 60 || sec >= 60) return null;
    final msText = m.group(4) ?? '0';
    final ms = int.parse(msText.padRight(3, '0'));
    return h * 3600 + min * 60 + sec + ms / 1000;
  }

  String stripTags(String line) => line
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll(RegExp(r'\{\\[^}]*\}'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .trim();

  final parsed = <({double start, double end, String text})>[];
  for (final block in clean.split(RegExp(r'\n[ \t]*\n'))) {
    final lines = block.split('\n');
    var timingIndex = -1;
    double? start;
    double? end;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.contains('-->')) continue;
      final parts = line.split('-->');
      if (parts.length != 2) continue;
      // End side may carry position coordinates after the time.
      final endToken = parts[1].trim().split(RegExp(r'\s+')).first;
      start = parseTime(parts[0]);
      end = parseTime(endToken);
      if (start != null && end != null) {
        timingIndex = i;
        break;
      }
      start = null;
      end = null;
    }
    if (timingIndex < 0 || start == null || end == null) continue;
    final cueText = [
      for (final line in lines.sublist(timingIndex + 1)) stripTags(line),
    ].where((l) => l.isNotEmpty).join('\n');
    if (cueText.isEmpty) continue;
    parsed.add((
      start: start,
      end: end > start ? end : start + 0.5,
      text: cueText,
    ));
  }
  parsed.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    return byStart != 0 ? byStart : a.end.compareTo(b.end);
  });
  return [
    for (var i = 0; i < parsed.length; i++)
      CaptionCue(
        id: '$idPrefix-${i + 1}',
        start: parsed[i].start,
        end: parsed[i].end,
        text: parsed[i].text,
      ),
  ];
}

/// FFmpeg `equalizer` band chain for an [AudioEqPreset] ('' for
/// none). Applied to the final mix in export; gains are modest so
/// EQ alone does not clip a healthy mix.
String audioEqFilterChain(AudioEqPreset preset) => switch (preset) {
  AudioEqPreset.none => '',
  AudioEqPreset.bassBoost =>
    'equalizer=f=80:width_type=o:width=1:g=6,'
        'equalizer=f=200:width_type=o:width=1:g=3,'
        'equalizer=f=8000:width_type=o:width=1:g=1',
  AudioEqPreset.voice =>
    'equalizer=f=200:width_type=o:width=1:g=-3,'
        'equalizer=f=1000:width_type=o:width=1:g=2,'
        'equalizer=f=3000:width_type=o:width=1:g=4,'
        'equalizer=f=6000:width_type=o:width=1:g=2',
  AudioEqPreset.bright =>
    'equalizer=f=100:width_type=o:width=1:g=-2,'
        'equalizer=f=4000:width_type=o:width=1:g=3,'
        'equalizer=f=8000:width_type=o:width=1:g=5,'
        'equalizer=f=12000:width_type=o:width=1:g=3',
};

/// Single-pass loudness normalization filter (export final mix).
/// -14 LUFS integrated / -1.5 dBTP ceiling matches common
/// short-form platform targets; single-pass (no measured
/// first pass), so it is an approximation, stated in the UI.
const String loudnormFilter = 'loudnorm=I=-14:TP=-1.5:LRA=11';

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

  /// Effective transition overlap (seconds) into each clip; index 0
  /// is always 0. Clamped sequentially so an overlap never eats a
  /// whole clip or the accumulated timeline before it.
  List<double> transitionDurations(List<Clip> clips);

  /// Timeline start time of each clip (transitions overlap, so a
  /// clip starts before the previous one ends).
  List<double> clipStartTimes(List<Clip> clips);

  /// Index of the clip under timeline time [t], or -1 when past the end.
  int clipIndexAt(List<Clip> clips, double t);

  /// Split the clip under [t] into two clips. Returns the new list, or the
  /// original list unchanged when [t] is on a boundary / out of range.
  List<Clip> splitAt(List<Clip> clips, double t);

  /// Clamp a trim window so start < end and both stay inside the source.
  ({double start, double end}) clampTrim(Clip clip, double start, double end);

  String captionsToSrt(List<CaptionCue> cues);

  /// ASS subtitles with karaoke `\\k` word timing when cues carry
  /// real word offsets; cues without words render as plain lines.
  String captionsToAss(List<CaptionCue> cues, CaptionStylePreset style);

  /// FFmpeg argument list (as data, not executed) for exporting [clips]
  /// with [settings]. Silent clips (`Clip.hasAudio == false`) get
  /// generated silence so concat works. When [burnInSrtPath] is given
  /// (and settings.burnCaptions), captions are burned in with the
  /// `subtitles` filter from that SRT file (written by the caller).
  List<String> exportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath, {
    String? burnInSrtPath,
  });
}

class LocalCoreService implements CoreService {
  const LocalCoreService();

  @override
  List<double> transitionDurations(List<Clip> clips) {
    final result = List<double>.filled(clips.length, 0);
    var acc = clips.isEmpty ? 0.0 : clips.first.duration;
    for (var i = 1; i < clips.length; i++) {
      final clip = clips[i];
      var d = 0.0;
      if (clip.transitionIn != TransitionType.none) {
        d = cleanTransitionDuration(clip.transitionDuration);
        // Never overlap more than 90% of either side or of the
        // accumulated timeline (xfade offset must stay > 0).
        final cap = [
          acc,
          clips[i - 1].duration,
          clip.duration,
        ].reduce((a, b) => a < b ? a : b);
        if (d > cap * 0.9) d = cap * 0.9;
        if (d < 0.04) d = 0; // below ~1 frame at 25fps: plain cut
      }
      result[i] = d;
      acc += clip.duration - d;
    }
    return result;
  }

  @override
  List<double> clipStartTimes(List<Clip> clips) {
    final transitions = transitionDurations(clips);
    final starts = <double>[];
    var acc = 0.0;
    for (var i = 0; i < clips.length; i++) {
      starts.add(acc);
      acc +=
          clips[i].duration - (i + 1 < clips.length ? transitions[i + 1] : 0);
    }
    return starts;
  }

  @override
  double totalDuration(List<Clip> clips) {
    if (clips.isEmpty) return 0;
    final starts = clipStartTimes(clips);
    return starts.last + clips.last.duration;
  }

  @override
  int clipIndexAt(List<Clip> clips, double t) {
    if (!t.isFinite || t < 0 || clips.isEmpty) return -1;
    if (t >= totalDuration(clips)) return -1;
    // During a transition overlap both clips are on screen; the
    // incoming clip is the selected/previewed one.
    final starts = clipStartTimes(clips);
    var index = 0;
    for (var i = 0; i < clips.length; i++) {
      if (starts[i] <= t) index = i;
    }
    return index;
  }

  @override
  List<Clip> splitAt(List<Clip> clips, double t) {
    final index = clipIndexAt(clips, t);
    if (index < 0) return clips;
    final clip = clips[index];
    final offset = t - clipStartTimes(clips)[index];
    if (offset <= 0.01 || offset >= clip.duration - 0.01) return clips;
    // Splitting inside a transition overlap would break the xfade
    // math; refuse (UI playhead can move past the overlap).
    if (offset < transitionDurations(clips)[index]) return clips;
    final kfSplit = splitKeyframes(clip.keyframes, offset);
    if (clip.isFrozen) {
      final left = clip.copyWith(
        freezeDuration: offset,
        keyframes: kfSplit.left,
      );
      final existingIds = clips.map((c) => c.id).toSet();
      var frId = '${clip.id}-b';
      var k = 2;
      while (existingIds.contains(frId)) {
        frId = '${clip.id}-b${k++}';
      }
      final right = clip.copyWith(
        id: frId,
        name: clip.name.endsWith('(2)') ? clip.name : '${clip.name} (2)',
        freezeDuration: clip.duration - offset,
        transitionIn: TransitionType.none,
        keyframes: kfSplit.right,
      );
      return [
        ...clips.sublist(0, index),
        left,
        right,
        ...clips.sublist(index + 1),
      ];
    }
    if (clip.isImage) {
      final left = clip.copyWith(
        imageDuration: offset,
        keyframes: kfSplit.left,
      );
      final existingIds = clips.map((c) => c.id).toSet();
      var imgId = '${clip.id}-b';
      var m = 2;
      while (existingIds.contains(imgId)) {
        imgId = '${clip.id}-b${m++}';
      }
      final right = clip.copyWith(
        id: imgId,
        name: clip.name.endsWith('(2)') ? clip.name : '${clip.name} (2)',
        imageDuration: clip.duration - offset,
        transitionIn: TransitionType.none,
        keyframes: kfSplit.right,
      );
      return [
        ...clips.sublist(0, index),
        left,
        right,
        ...clips.sublist(index + 1),
      ];
    }
    final cut = clip.trimStart + offset * clip.effectiveSpeed;
    final left = clip.copyWith(trimEnd: cut, keyframes: kfSplit.left);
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
      transitionIn: TransitionType.none,
      keyframes: kfSplit.right,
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

  String _assTime(double seconds) {
    final clean = seconds.isFinite && seconds > 0 ? seconds : 0.0;
    final cs = (clean * 100).round();
    final h = cs ~/ 360000;
    final m = (cs % 360000) ~/ 6000;
    final sec = (cs % 6000) ~/ 100;
    String two(int v) => v.toString().padLeft(2, '0');
    return '$h:${two(m)}:${two(sec)}.${two(cs % 100)}';
  }

  @override
  String captionsToAss(List<CaptionCue> cues, CaptionStylePreset style) {
    String esc(String t) => t
        .replaceAll(r'\', '')
        .replaceAll('{', '(')
        .replaceAll('}', ')')
        .replaceAll('\r\n', '\\N')
        .replaceAll('\n', '\\N')
        .trim();
    final buf = StringBuffer()
      ..writeln('[Script Info]')
      ..writeln('ScriptType: v4.00+')
      ..writeln('PlayResX: 1080')
      ..writeln('PlayResY: 1920')
      ..writeln()
      ..writeln('[V4+ Styles]')
      ..writeln(
        'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, '
        'OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, '
        'ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, '
        'Alignment, MarginL, MarginR, MarginV, Encoding',
      )
      // Primary = sung/highlight colour, Secondary = upcoming words.
      ..writeln(
        'Style: Default,Arial,${style.previewFontSize.round() + 28},'
        '&H0000FFFF,&H00FFFFFF,&H80000000,&H00000000,'
        '${style.previewBold ? -1 : 0},0,0,0,100,100,0,0,1,2,0,'
        '${style.position == CaptionPosition.top
            ? 8
            : style.position == CaptionPosition.center
            ? 5
            : 2},'
        '24,24,32,1',
      )
      ..writeln()
      ..writeln('[Events]')
      ..writeln(
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, '
        'MarginV, Effect, Text',
      );
    final sorted = [...cues]..sort((a, b) => a.start.compareTo(b.start));
    for (final cue in sorted) {
      if (cue.text.trim().isEmpty) continue;
      final start = cue.start.isFinite && cue.start > 0 ? cue.start : 0.0;
      final end = cue.end.isFinite && cue.end > start ? cue.end : start + 0.5;
      String text;
      final words = cue.words.where((w) => w.text.trim().isNotEmpty).toList();
      if (words.isEmpty) {
        text = esc(cue.text);
      } else {
        // Karaoke sweep: each word highlighted for its real duration;
        // gaps before/between words become leading \k silence so the
        // highlight stays in sync with the audio.
        final b = StringBuffer();
        var cursor = start;
        for (final w in words) {
          final gapCs = ((w.start - cursor) * 100).round();
          if (gapCs > 0) b.write('{\\k$gapCs}');
          final durCs = ((w.end - w.start) * 100).round().clamp(1, 360000);
          b.write('{\\k$durCs}${esc(w.text)} ');
          cursor = w.end;
        }
        text = b.toString().trimRight();
      }
      buf.writeln(
        'Dialogue: 0,${_assTime(start)},${_assTime(end)},Default,,0,0,0,,$text',
      );
    }
    return buf.toString();
  }

  @override
  List<String> exportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath, {
    String? burnInSrtPath,
  }) {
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
    String fmt(double v) => v.toStringAsFixed(3);
    String filterChain(FilterPreset f) => switch (f) {
      FilterPreset.none => '',
      FilterPreset.vivid => 'eq=brightness=0.02:contrast=1.12:saturation=1.35,',
      FilterPreset.warm =>
        'eq=brightness=0.03:contrast=1.05:saturation=1.15,'
            'colorbalance=rs=0.12:gs=0.02:bs=-0.12,',
      FilterPreset.cool =>
        'eq=contrast=1.05:saturation=1.08,'
            'colorbalance=rs=-0.10:gs=0.0:bs=0.14,',
      FilterPreset.mono => 'hue=s=0,eq=contrast=1.10:brightness=0.01,',
      FilterPreset.sunset =>
        'eq=brightness=0.02:contrast=1.08:saturation=1.30,'
            'colorbalance=rs=0.20:gs=-0.02:bs=-0.20,',
      FilterPreset.golden =>
        'eq=brightness=0.05:contrast=1.04:saturation=1.20,'
            'colorbalance=rs=0.14:gs=0.05:bs=-0.14,',
      FilterPreset.vintage =>
        'eq=brightness=0.02:contrast=0.92:saturation=0.72,'
            'colorbalance=rs=0.10:gs=0.03:bs=-0.08,vignette=PI/5,',
      FilterPreset.forest =>
        'eq=contrast=1.06:saturation=1.18,'
            'colorbalance=rs=-0.08:gs=0.12:bs=-0.04,',
      FilterPreset.pastel =>
        'eq=brightness=0.06:contrast=0.88:saturation=0.78,',
      FilterPreset.noir =>
        'hue=s=0,eq=contrast=1.35:brightness=-0.02,vignette=PI/4,',
      FilterPreset.dramatic =>
        'eq=contrast=1.28:saturation=1.12:brightness=-0.02,'
            'vignette=PI/5,',
    };
    String escapeDrawtext(String text) => text
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(r'\', r'\\')
        .replaceAll(':', r'\:')
        .replaceAll("'", r"\'")
        .replaceAll('%', r'\%')
        .replaceAll('[', r'\[')
        .replaceAll(']', r'\]')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,');
    // Colour filter + fades + text/sticker + final format. For a
    // background-composited clip this runs AFTER the foreground is
    // overlaid on its background, so fades fade the whole frame
    // (not just the keyed subject) and text sits on top.
    String clipPostChain(Clip clip) {
      final dur = clip.duration;
      final fadeIn = cleanFade(clip.fadeIn).clamp(0, dur / 2).toDouble();
      final fadeOut = cleanFade(clip.fadeOut).clamp(0, dur / 2).toDouble();
      final buf = StringBuffer()..write(filterChain(clip.filter));
      if (fadeIn > 0) buf.write('fade=t=in:st=0:d=${fmt(fadeIn)},');
      if (fadeOut > 0 && dur > fadeOut) {
        buf.write('fade=t=out:st=${fmt(dur - fadeOut)}:d=${fmt(fadeOut)},');
      }
      final text = escapeDrawtext(clip.textOverlay);
      if (text.isNotEmpty) {
        buf.write(
          "drawtext=text='$text':fontsize=h/18:fontcolor=white:"
          'borderw=2:bordercolor=black@0.7:box=1:boxcolor=black@0.35:'
          'boxborderw=12:x=(w-text_w)/2:y=h-text_h-h/12,',
        );
      }
      final sticker = escapeDrawtext(clip.sticker);
      if (sticker.isNotEmpty) {
        final pos = switch (clip.stickerPosition) {
          StickerPosition.topRight => 'x=w-text_w-w/24:y=h/24',
          StickerPosition.topLeft => 'x=w/24:y=h/24',
          StickerPosition.bottomRight => 'x=w-text_w-w/24:y=h-text_h-h/8',
          StickerPosition.center => 'x=(w-text_w)/2:y=(h-text_h)/2',
        };
        buf.write(
          "drawtext=text='$sticker':fontsize=h/8:fontcolor=white:"
          'borderw=2:bordercolor=black@0.7:$pos,',
        );
      }
      buf.write('format=yuv420p');
      return buf.toString();
    }

    // Per-clip video chain: fit/crop, speed, keyframes, chroma/mask.
    // With [alphaForeground] the chain stops at yuva420p (key/mask
    // alpha kept, no colour/fade/text yet) so the caller can
    // overlay it on the clip's background media, then run
    // [clipPostChain]. Without it, chroma/mask drop alpha over
    // black (v0.6 behaviour) and the post chain runs inline.
    String videoChain(Clip clip, {bool alphaForeground = false}) {
      final fit = settings.fitMode == FitMode.crop
          ? 'scale=$width:$height:force_original_aspect_ratio=increase'
                ':force_divisible_by=2,crop=$width:$height,'
          : 'scale=$width:$height:force_original_aspect_ratio=decrease'
                ':force_divisible_by=2,'
                'pad=$width:$height:(ow-iw)/2:(oh-ih)/2,';
      final dur = clip.duration;
      final orient = StringBuffer();
      // Rotate/flip first so fit/crop sees the oriented frame.
      // transpose=1 is 90 CW, =2 is 90 CCW (270 CW); 180 = both flips
      // via transpose twice would swap twice — use hflip+vflip.
      switch (cleanRotation(clip.rotationDeg)) {
        case 90:
          orient.write('transpose=1,');
        case 180:
          orient.write('hflip,vflip,');
        case 270:
          orient.write('transpose=2,');
      }
      if (clip.flipH) orient.write('hflip,');
      if (clip.flipV) orient.write('vflip,');
      if (clip.reversed && !clip.isImage) orient.write('reverse,');
      final buf = StringBuffer()..write(orient);
      if (clip.isFrozen) {
        // First frame of the trim window, looped for freezeDuration.
        buf.write(
          'trim=start_frame=0:end_frame=1,setpts=PTS-STARTPTS,'
          'loop=loop=-1:size=1:start=0,'
          'trim=duration=${fmt(dur)},setpts=PTS-STARTPTS,',
        );
      }
      buf
        ..write(fit)
        ..write(
          'setsar=1,setpts=(PTS-STARTPTS)/${fmt(clip.isFrozen ? 1 : clip.effectiveSpeed)},'
          'fps=$fps,',
        );
      if (clip.animation != AnimationPreset.none && dur > 0) {
        // Basic keyframe preset: slow zoom across the clip via
        // zoompan. Pre-scale 2x to reduce zoompan jitter; z ramps
        // 1.0<->1.5 linearly over the clip's frame count. Commas
        // inside min()/max() are escaped for the filtergraph.
        final frames = (dur * fps).round().clamp(1, 1 << 30);
        final (z, x) = switch (clip.animation) {
          AnimationPreset.zoomIn => (
            'min(1+0.5*on/$frames\\,1.5)',
            'iw/2-(iw/zoom/2)',
          ),
          AnimationPreset.zoomOut => (
            'max(1.5-0.5*on/$frames\\,1)',
            'iw/2-(iw/zoom/2)',
          ),
          // Pan at fixed 1.25x zoom, x ramps across the frame.
          AnimationPreset.panLeft => ('1.25', '(iw-iw/zoom)*(1-on/$frames)'),
          AnimationPreset.panRight => ('1.25', '(iw-iw/zoom)*on/$frames'),
          AnimationPreset.pulse => (
            '1.15+0.10*sin(2*PI*on/$frames)',
            'iw/2-(iw/zoom/2)',
          ),
          AnimationPreset.none => ('1', 'iw/2-(iw/zoom/2)'),
        };
        buf.write(
          'scale=iw*2:ih*2,'
          "zoompan=z='$z':d=1:x='$x':"
          "y='ih/2-(ih/zoom/2)':s=${width}x$height:fps=$fps,",
        );
      }
      // Free keyframes after the zoom preset, before colour/fades/
      // text so overlays stay fixed while the frame moves.
      buf.write(keyframeFilterChain(clip, width, height));
      // Chroma key: key to alpha + despill. Over background media
      // the alpha is kept for compositing; otherwise it is dropped
      // (transparent becomes black in yuv420p). Real FFmpeg
      // chromakey; preview is badge-only.
      if (clip.chromaKey != ChromaKeyPreset.none) {
        final sim = fmt(cleanChromaSimilarity(clip.chromaSimilarity));
        final type = clip.chromaKey == ChromaKeyPreset.blue ? 'blue' : 'green';
        buf.write(
          'format=yuva420p,chromakey=${clip.chromaKey.ffmpegColor}'
          ':$sim:0.10,despill=type=$type'
          '${alphaForeground ? '' : ',format=yuv420p'},',
        );
      }
      // Shape mask via geq alpha (outside = background when
      // compositing, else black after the format drop).
      if (clip.maskShape != MaskShape.none) {
        final alpha = switch (clip.maskShape) {
          MaskShape.circle =>
            'if(lte(pow((X-W/2)/(W/2)\\,2)+pow((Y-H/2)/(H/2)\\,2)\\,1)\\,255\\,0)',
          MaskShape.rectangle =>
            'if(between(X\\,W*0.08\\,W*0.92)*between(Y\\,H*0.08\\,H*0.92)\\,255\\,0)',
          MaskShape.rounded =>
            'if(between(X\\,W*0.04\\,W*0.96)*between(Y\\,H*0.04\\,H*0.96)\\,255\\,0)',
          MaskShape.none => '255',
        };
        buf.write(
          "format=yuva420p,geq=r='r(X\\,Y)':g='g(X\\,Y)'"
          ":b='b(X\\,Y)':a='$alpha',format=yuv420p,",
        );
      }
      if (alphaForeground) {
        buf.write('format=yuva420p');
      } else {
        buf.write(clipPostChain(clip));
      }
      return buf.toString();
    }

    // Per-clip audio chain: resample, tempo (chained for <0.5x), gain, fades.
    String audioChain(Clip clip) {
      final dur = clip.duration;
      final fadeIn = cleanFade(clip.fadeIn).clamp(0, dur / 2).toDouble();
      final fadeOut = cleanFade(clip.fadeOut).clamp(0, dur / 2).toDouble();
      var remaining = clip.effectiveSpeed;
      final tempos = <String>[];
      while (remaining < 0.5) {
        tempos.add('atempo=0.500');
        remaining /= 0.5;
      }
      while (remaining > 2.0) {
        tempos.add('atempo=2.000');
        remaining /= 2.0;
      }
      if ((remaining - 1).abs() > 0.001) {
        tempos.add('atempo=${fmt(remaining)}');
      }
      final buf = StringBuffer(
        '${clip.reversed ? 'areverse,' : ''}'
        'aresample=48000:async=1:first_pts=0,'
        'aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,'
        'asetpts=PTS-STARTPTS',
      );
      if (clip.noiseReduction) {
        // FFT denoise (export only; preview cannot play audio).
        buf.write(',afftdn=nr=12:nf=-25');
      }
      for (final t in tempos) {
        buf.write(',$t');
      }
      if ((clip.effectiveVolume - 1).abs() > 0.001) {
        buf.write(',volume=${fmt(clip.effectiveVolume)}');
      }
      if (fadeIn > 0) buf.write(',afade=t=in:st=0:d=${fmt(fadeIn)}');
      if (fadeOut > 0 && dur > fadeOut) {
        buf.write(',afade=t=out:st=${fmt(dur - fadeOut)}:d=${fmt(fadeOut)}');
      }
      return buf.toString();
    }

    // Silent clip: generated silence trimmed to the clip's timeline
    // duration, same format concat expects from real audio chains.
    String silenceChain(Clip clip) =>
        'anullsrc=channel_layout=stereo:sample_rate=48000,'
        'atrim=0:${fmt(clip.duration)},asetpts=PTS-STARTPTS,'
        'aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo';
    // Escape an SRT path for the subtitles filter argument. Backslashes
    // become forward slashes (FFmpeg accepts them on Windows too); the
    // drive colon and filter metacharacters are escaped.
    String escapeSubtitlePath(String path) => path
        .replaceAll(r'\', '/')
        .replaceAll(':', r'\:')
        .replaceAll("'", r"\'")
        .replaceAll(',', r'\,')
        .replaceAll(';', r'\;')
        .replaceAll('[', r'\[')
        .replaceAll(']', r'\]');
    final burnIn =
        settings.burnCaptions &&
        burnInSrtPath != null &&
        burnInSrtPath.trim().isNotEmpty;
    String subtitlesFilter() =>
        "subtitles=filename='${escapeSubtitlePath(burnInSrtPath!.trim())}'"
        ":force_style='${settings.captionStyle.forceStyle}'";

    final transitions = transitionDurations(clips);
    final totalDuration = this.totalDuration(clips);
    // Multi-track audio: tracks starting at/after the timeline end
    // cannot be heard and are dropped from the plan.
    final tracks = settings.effectiveAudioTracks
        .where(
          (t) =>
              t.sourcePath.trim().isNotEmpty &&
              cleanStartOffset(t.startOffset) < totalDuration,
        )
        .toList();
    final hasMusic = tracks.isNotEmpty;
    // Extra input indexing, in order: clips, then per-clip
    // background media (chroma/mask compositing), then the PIP
    // overlay, then audio tracks. Track indices below use
    // [trackInputBase] — never clips.length directly.
    final bgInputIndex = <int, int>{};
    var nextInput = clips.length;
    for (var i = 0; i < clips.length; i++) {
      if (clips[i].hasBackgroundComposite) {
        bgInputIndex[i] = nextInput++;
      }
    }
    final overlayStart = cleanOverlayTime(settings.overlayStart);
    // An overlay starting at/after the timeline end can never be
    // seen; drop it from the plan instead of adding a dead input.
    final hasOverlay = settings.hasOverlay && overlayStart < totalDuration;
    final overlayInputIndex = hasOverlay ? nextInput++ : -1;
    final overlayDuration = cleanOverlayTime(settings.overlayDuration);
    final overlayEnd = overlayDuration > 0
        ? (overlayStart + overlayDuration).clamp(0, totalDuration).toDouble()
        : totalDuration;
    final trackInputBase = nextInput;
    // Final-mix audio: EQ bands then single-pass loudnorm.
    final eqChain = audioEqFilterChain(settings.audioEq);
    final finalAudioChain = [
      if (eqChain.isNotEmpty) eqChain,
      // loudnorm resamples internally and pads the tail; trim
      // back to the timeline so export duration stays exact.
      if (settings.loudnorm)
        '$loudnormFilter,aresample=48000,'
            'atrim=0:${fmt(totalDuration)},asetpts=PTS-STARTPTS',
    ].join(',');
    final args = <String>['ffmpeg', '-y'];
    for (final clip in clips) {
      if (clip.isImage) {
        // Still photo looped for its display duration at export fps.
        args.addAll([
          '-loop',
          '1',
          '-framerate',
          '$fps',
          '-t',
          fmt(clip.duration),
          '-i',
          clip.sourcePath,
        ]);
        continue;
      }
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
    // Background media inputs (image looped for the clip, video
    // looped and trimmed in the graph). Their audio is not used.
    for (final entry in bgInputIndex.entries) {
      final clip = clips[entry.key];
      final bgPath = clip.backgroundPath.trim();
      if (isImageMediaPath(bgPath)) {
        args.addAll([
          '-loop',
          '1',
          '-framerate',
          '$fps',
          '-t',
          fmt(clip.duration),
          '-i',
          bgPath,
        ]);
      } else {
        args.addAll(['-stream_loop', '-1', '-i', bgPath]);
      }
    }
    // PIP overlay input (image looped / video looped; windowed by
    // overlay enable in the graph). Its audio is not mixed.
    if (hasOverlay) {
      final overlayPath = settings.overlayPath.trim();
      if (isImageMediaPath(overlayPath)) {
        args.addAll([
          '-loop',
          '1',
          '-framerate',
          '$fps',
          '-t',
          fmt(totalDuration),
          '-i',
          overlayPath,
        ]);
      } else {
        args.addAll(['-stream_loop', '-1', '-i', overlayPath]);
      }
    }
    for (final track in tracks) {
      // Looping tracks repeat to cover the timeline; trimmed in graph.
      if (track.loop) args.addAll(['-stream_loop', '-1']);
      args.addAll(['-i', track.sourcePath]);
    }
    // Background compositing, PIP overlay and final-mix EQ/
    // loudnorm all need filter_complex even for a single clip.
    final useComplex =
        clips.length > 1 ||
        burnIn ||
        hasMusic ||
        bgInputIndex.isNotEmpty ||
        hasOverlay ||
        finalAudioChain.isNotEmpty ||
        clips.any((c) => !c.hasAudio || c.isImage || c.isFrozen);
    if (useComplex) {
      // Normalize every input to the same size/fps/SAR and audio format
      // BEFORE concat (concat rejects mismatched streams), and keep all
      // filtering inside filter_complex: FFmpeg refuses -vf together with
      // -filter_complex on the same stream. Silent clips contribute
      // generated silence (anullsrc) instead of a missing [i:a] stream.
      final chains = <String>[];
      for (var i = 0; i < clips.length; i++) {
        final bgIndex = bgInputIndex[i];
        if (bgIndex != null) {
          // Background scaled/cropped to the frame at export fps,
          // foreground keeps chroma/mask alpha, composited per
          // clip BEFORE concat/xfade; colour/fade/text run after
          // the composite (clipPostChain).
          chains.add(
            '[$bgIndex:v]scale=$width:$height'
            ':force_original_aspect_ratio=increase'
            ':force_divisible_by=2,crop=$width:$height,'
            'setsar=1,fps=$fps,trim=duration=${fmt(clips[i].duration)},'
            'setpts=PTS-STARTPTS,format=yuv420p[bg$i]',
          );
          chains.add(
            '[$i:v]${videoChain(clips[i], alphaForeground: true)}[fg$i]',
          );
          chains.add(
            '[bg$i][fg$i]overlay=0:0:format=auto:shortest=1,'
            '${clipPostChain(clips[i])}[v$i]',
          );
        } else {
          chains.add('[$i:v]${videoChain(clips[i])}[v$i]');
        }
        chains.add(
          clips[i].hasAudio && !clips[i].isFrozen
              ? '[$i:a]${audioChain(clips[i])}[a$i]'
              : '${silenceChain(clips[i])}[a$i]',
        );
      }
      var videoLabel = 'v0';
      var audioLabel = 'a0';
      if (clips.length > 1 && transitions.every((d) => d == 0)) {
        final inputs = List.generate(clips.length, (i) => '[v$i][a$i]').join();
        chains.add('${inputs}concat=n=${clips.length}:v=1:a=1[v][a]');
        videoLabel = 'v';
        audioLabel = 'a';
      } else if (clips.length > 1) {
        // Pairwise join: xfade+acrossfade where a transition is set
        // (offset = accumulated duration - overlap), plain concat
        // where it is a cut. Accumulated duration shrinks by each
        // overlap, matching totalDuration/caption/music timing.
        var acc = clips.first.duration;
        for (var i = 1; i < clips.length; i++) {
          final d = transitions[i];
          if (d > 0) {
            chains.add(
              '[$videoLabel][v$i]xfade=transition='
              '${clips[i].transitionIn.xfadeName}:duration=${fmt(d)}:'
              'offset=${fmt(acc - d)}[xv$i]',
            );
            chains.add('[$audioLabel][a$i]acrossfade=d=${fmt(d)}[xa$i]');
            videoLabel = 'xv$i';
            audioLabel = 'xa$i';
            acc += clips[i].duration - d;
          } else {
            chains.add('[$videoLabel][v$i]concat=n=2:v=1:a=0[xv$i]');
            chains.add('[$audioLabel][a$i]concat=n=2:v=0:a=1[xa$i]');
            videoLabel = 'xv$i';
            audioLabel = 'xa$i';
            acc += clips[i].duration;
          }
        }
      }
      if (hasOverlay) {
        // PIP: scaled to overlayScale of frame width, timestamps
        // shifted to its start so a video overlay plays from its
        // beginning inside the enable window.
        final overlayWidth = even(
          (width * cleanOverlayScale(settings.overlayScale)).round(),
        );
        final margin = (width * 0.03).round().clamp(8, 48);
        final (ox, oy) = switch (settings.overlayPosition) {
          OverlayPosition.topLeft => ('$margin', '$margin'),
          OverlayPosition.topRight => ('W-w-$margin', '$margin'),
          OverlayPosition.bottomLeft => ('$margin', 'H-h-$margin'),
          OverlayPosition.bottomRight => ('W-w-$margin', 'H-h-$margin'),
        };
        chains.add(
          '[$overlayInputIndex:v]scale=$overlayWidth:-2,setsar=1,'
          'fps=$fps,format=yuva420p,'
          'setpts=PTS-STARTPTS+${fmt(overlayStart)}/TB[ov]',
        );
        // shortest=1: the shifted overlay input outlives the
        // timeline by overlayStart; without it framesync repeats
        // the last main frame until the overlay input ends.
        chains.add(
          "[$videoLabel][ov]overlay=x=$ox:y=$oy:format=auto:shortest=1:"
          "enable='between(t\\,${fmt(overlayStart)}\\,${fmt(overlayEnd)})'"
          '[vpip]',
        );
        videoLabel = 'vpip';
      }
      if (burnIn) {
        chains.add('[$videoLabel]${subtitlesFilter()}[vout]');
        videoLabel = 'vout';
      }
      if (hasMusic) {
        for (var i = 0; i < tracks.length; i++) {
          final track = tracks[i];
          final offset = cleanStartOffset(track.startOffset);
          final delayMs = (offset * 1000).round();
          chains.add(
            '[${trackInputBase + i}:a]aresample=48000:async=1:first_pts=0,'
            'aformat=sample_fmts=fltp:sample_rates=48000:'
            'channel_layouts=stereo,'
            'volume=${fmt(cleanVolume(track.volume))},'
            'atrim=0:${fmt(totalDuration - offset)},asetpts=PTS-STARTPTS'
            '${delayMs > 0 ? ',adelay=$delayMs|$delayMs' : ''}[trk$i]',
          );
        }
        final musicIdx = [
          for (var i = 0; i < tracks.length; i++)
            if (tracks[i].kind == AudioTrackKind.music) i,
        ];
        final voiceIdx = [
          for (var i = 0; i < tracks.length; i++)
            if (tracks[i].kind == AudioTrackKind.voice) i,
        ];
        final duckRanges = settings.duckRanges
            .where((r) => r.end > r.start && r.start < totalDuration)
            .toList();
        final duck =
            settings.duckMusic &&
            musicIdx.isNotEmpty &&
            (voiceIdx.isNotEmpty || duckRanges.isNotEmpty);
        if (!duck) {
          final labels = StringBuffer('[$audioLabel]');
          for (var i = 0; i < tracks.length; i++) {
            labels.write('[trk$i]');
          }
          // normalize=0 keeps clip audio at full level; track gain
          // is the user's volume slider, not amix auto-ducking.
          chains.add(
            '${labels}amix=inputs=${tracks.length + 1}:duration=first:'
            'dropout_transition=0:normalize=0[aout]',
          );
        } else {
          // Auto-duck: music is sidechain-compressed by the voice
          // tracks (real level detection) and/or pulled down by a
          // volume envelope under caption cues (speech in clip
          // audio). Voice itself mixes at full level.
          String mixOf(List<int> idx, String label) {
            if (idx.length == 1) return 'trk${idx.single}';
            final ins = idx.map((i) => '[trk$i]').join();
            chains.add(
              '${ins}amix=inputs=${idx.length}:duration=longest:'
              'dropout_transition=0:normalize=0[$label]',
            );
            return label;
          }

          var musicLabel = mixOf(musicIdx, 'musicall');
          if (duckRanges.isNotEmpty) {
            // volume eval=frame with between() per cue; commas in
            // the expression are escaped for filter_complex.
            final cond = duckRanges
                .map(
                  (r) =>
                      'between(t\\,${fmt(r.start.clamp(0, totalDuration))}'
                      '\\,${fmt(r.end.clamp(0, totalDuration))})',
                )
                .join('+');
            chains.add(
              "[$musicLabel]volume='if($cond\\,0.25\\,1)':eval=frame"
              '[musicenv]',
            );
            musicLabel = 'musicenv';
          }
          String? voiceLabel;
          if (voiceIdx.isNotEmpty) {
            final voiceAll = mixOf(voiceIdx, 'voiceall');
            chains.add('[$voiceAll]asplit=2[voicekey][voicemix]');
            chains.add(
              '[$musicLabel][voicekey]sidechaincompress='
              'threshold=0.02:ratio=8:attack=20:release=300:makeup=1'
              '[musicduck]',
            );
            musicLabel = 'musicduck';
            voiceLabel = 'voicemix';
          }
          final inputs = voiceLabel == null ? 2 : 3;
          chains.add(
            '[$audioLabel][$musicLabel]'
            '${voiceLabel == null ? '' : '[$voiceLabel]'}'
            'amix=inputs=$inputs:duration=first:'
            'dropout_transition=0:normalize=0[aout]',
          );
        }
        audioLabel = 'aout';
      }
      if (finalAudioChain.isNotEmpty) {
        chains.add('[$audioLabel]$finalAudioChain[afinal]');
        audioLabel = 'afinal';
      }
      args.addAll([
        '-filter_complex',
        chains.join(';'),
        '-map',
        '[$videoLabel]',
        '-map',
        '[$audioLabel]',
      ]);
    } else {
      args.addAll([
        '-vf',
        videoChain(clips.single),
        '-af',
        audioChain(clips.single),
        '-map',
        '0:v:0',
        '-map',
        '0:a?',
      ]);
    }
    args.addAll([
      '-c:v',
      'libx264',
      '-b:v',
      '${bitrate}k',
      '-r',
      '$fps',
      '-pix_fmt',
      'yuv420p',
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
