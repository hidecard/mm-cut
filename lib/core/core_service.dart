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
    if (clip.isImage) {
      final left = clip.copyWith(imageDuration: offset);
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
      );
      return [
        ...clips.sublist(0, index),
        left,
        right,
        ...clips.sublist(index + 1),
      ];
    }
    final cut = clip.trimStart + offset * clip.effectiveSpeed;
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
    // Per-clip video chain: fit/crop, speed, filter, fades, text overlay.
    String videoChain(Clip clip) {
      final fit = settings.fitMode == FitMode.crop
          ? 'scale=$width:$height:force_original_aspect_ratio=increase'
                ':force_divisible_by=2,crop=$width:$height,'
          : 'scale=$width:$height:force_original_aspect_ratio=decrease'
                ':force_divisible_by=2,'
                'pad=$width:$height:(ow-iw)/2:(oh-ih)/2,';
      final dur = clip.duration;
      final fadeIn = cleanFade(clip.fadeIn).clamp(0, dur / 2).toDouble();
      final fadeOut = cleanFade(clip.fadeOut).clamp(0, dur / 2).toDouble();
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
      final buf = StringBuffer()
        ..write(orient)
        ..write(fit)
        ..write(
          'setsar=1,setpts=(PTS-STARTPTS)/${fmt(clip.effectiveSpeed)},'
          'fps=$fps,',
        )
        ..write(filterChain(clip.filter));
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
      buf.write('format=yuv420p');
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
        ":force_style='FontSize=18,PrimaryColour=&HFFFFFF,"
        "OutlineColour=&H80000000,BorderStyle=1,Outline=2,MarginV=24'";

    final music = settings.backgroundTrack;
    final hasMusic = music != null && music.sourcePath.trim().isNotEmpty;
    final totalDuration = clips.fold(0.0, (sum, c) => sum + c.duration);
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
    if (hasMusic) {
      // Loop music to cover the timeline; trimmed in the graph.
      args.addAll(['-stream_loop', '-1', '-i', music.sourcePath]);
    }
    final useComplex =
        clips.length > 1 ||
        burnIn ||
        hasMusic ||
        clips.any((c) => !c.hasAudio || c.isImage);
    if (useComplex) {
      // Normalize every input to the same size/fps/SAR and audio format
      // BEFORE concat (concat rejects mismatched streams), and keep all
      // filtering inside filter_complex: FFmpeg refuses -vf together with
      // -filter_complex on the same stream. Silent clips contribute
      // generated silence (anullsrc) instead of a missing [i:a] stream.
      final chains = <String>[];
      for (var i = 0; i < clips.length; i++) {
        chains.add('[$i:v]${videoChain(clips[i])}[v$i]');
        chains.add(
          clips[i].hasAudio
              ? '[$i:a]${audioChain(clips[i])}[a$i]'
              : '${silenceChain(clips[i])}[a$i]',
        );
      }
      var videoLabel = 'v0';
      var audioLabel = 'a0';
      if (clips.length > 1) {
        final inputs = List.generate(clips.length, (i) => '[v$i][a$i]').join();
        chains.add('${inputs}concat=n=${clips.length}:v=1:a=1[v][a]');
        videoLabel = 'v';
        audioLabel = 'a';
      }
      if (burnIn) {
        chains.add('[$videoLabel]${subtitlesFilter()}[vout]');
        videoLabel = 'vout';
      }
      if (hasMusic) {
        final musicIndex = clips.length;
        chains.add(
          '[$musicIndex:a]aresample=48000:async=1:first_pts=0,'
          'aformat=sample_fmts=fltp:sample_rates=48000:'
          'channel_layouts=stereo,'
          'volume=${fmt(cleanVolume(music.volume))},'
          'atrim=0:${fmt(totalDuration)},asetpts=PTS-STARTPTS[bgm]',
        );
        // normalize=0 keeps clip audio at full level; music gain is
        // the user's volume slider, not amix auto-ducking.
        chains.add(
          '[$audioLabel][bgm]amix=inputs=2:duration=first:'
          'dropout_transition=0:normalize=0[aout]',
        );
        audioLabel = 'aout';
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
