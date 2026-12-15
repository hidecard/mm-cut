import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/ffmpeg_tools.dart';
import 'package:mm_cut/core/media_import.dart';
import 'package:mm_cut/core/media_probe_io.dart';

class FakeProcessHandle implements ProcessHandle {
  FakeProcessHandle({
    required List<String> stdout,
    List<String> stderr = const [],
    required int exit,
    this.onKill,
    bool hangUntilKill = false,
  }) : _stdout = stdout,
       _stderr = stderr,
       _exit = exit,
       _hangUntilKill = hangUntilKill;

  final List<String> _stdout;
  final List<String> _stderr;
  final int _exit;
  final void Function()? onKill;
  final bool _hangUntilKill;
  final Completer<int> _exitCompleter = Completer<int>();
  bool killed = false;

  @override
  Stream<String> get stdoutLines => Stream.fromIterable(_stdout);

  @override
  Stream<String> get stderrLines => Stream.fromIterable(_stderr);

  @override
  Future<int> get exitCode {
    if (_hangUntilKill) return _exitCompleter.future;
    return Future.value(_exit);
  }

  @override
  bool kill() {
    killed = true;
    onKill?.call();
    if (!_exitCompleter.isCompleted) _exitCompleter.complete(-15);
    return true;
  }
}

void main() {
  group('FfmpegProgressParser', () {
    test('parses progress blocks, out_time_ms is microseconds', () {
      final parser = FfmpegProgressParser();
      expect(parser.addLine('frame=30'), isNull);
      expect(parser.addLine('out_time_ms=1500000'), isNull);
      expect(parser.addLine('speed=2.5x'), isNull);
      final sample = parser.addLine('progress=continue')!;
      expect(sample.outTimeSeconds, 1.5);
      expect(sample.frame, 30);
      expect(sample.speed, 2.5);
      expect(sample.ended, isFalse);
      expect(sample.fractionOf(3), 0.5);
      expect(sample.fractionOf(null), isNull);
      expect(sample.fractionOf(0), isNull);
    });

    test('out_time timestamp and progress=end', () {
      final parser = FfmpegProgressParser();
      parser.addLine('out_time=00:01:02.500000');
      final sample = parser.addLine('progress=end')!;
      expect(sample.outTimeSeconds, 62.5);
      expect(sample.ended, isTrue);
    });

    test('stderr time= fallback parser', () {
      expect(
        parseFfmpegStderrTime(
          'frame= 123 fps=30 time=00:00:04.12 bitrate=1000kbits/s',
        ),
        closeTo(4.12, 0.001),
      );
      expect(parseFfmpegStderrTime('no time here'), isNull);
    });
  });

  group('parseFfprobeJson', () {
    test('format duration + streams', () {
      final info = parseFfprobeJson('''
{"streams":[
 {"codec_type":"video","width":1280,"height":720,"duration":"9.5"},
 {"codec_type":"audio","duration":"9.4"}],
 "format":{"format_name":"matroska,webm","duration":"10.25"}}''')!;
      expect(info.durationSeconds, 10.25);
      expect(info.hasVideo, isTrue);
      expect(info.hasAudio, isTrue);
      expect(info.width, 1280);
      expect(info.formatName, 'matroska,webm');
    });

    test('stream duration fallback, malformed JSON, no duration', () {
      expect(
        parseFfprobeJson(
          '{"streams":[{"codec_type":"audio","duration":"3.5"}]}',
        )!.durationSeconds,
        3.5,
      );
      expect(parseFfprobeJson('not json'), isNull);
      expect(
        parseFfprobeJson('{"format":{"duration":"N/A"}}')!.durationSeconds,
        isNull,
      );
      expect(
        parseFfprobeJson('{"format":{"duration":"0"}}')!.durationSeconds,
        isNull,
      );
    });
  });

  group('ffmpegCandidatePaths', () {
    test('order: user, env, bundled, PATH; windows exe suffix', () {
      final paths = ffmpegCandidatePaths(
        name: 'ffmpeg',
        isWindows: true,
        userPath: r'C:\tools\ffmpeg.exe',
        envPath: r'D:\ff\ffmpeg.exe',
        executableDir: r'C:\Program Files\MmCut',
        pathEnv: r'C:\Windows;C:\bin',
      );
      expect(paths, [
        r'C:\tools\ffmpeg.exe',
        r'D:\ff\ffmpeg.exe',
        r'C:\Program Files\MmCut\ffmpeg\ffmpeg.exe',
        r'C:\Program Files\MmCut\ffmpeg.exe',
        r'C:\Windows\ffmpeg.exe',
        r'C:\bin\ffmpeg.exe',
      ]);
    });

    test('posix paths, duplicates removed', () {
      final paths = ffmpegCandidatePaths(
        name: 'ffprobe',
        isWindows: false,
        executableDir: '/opt/mmcut',
        pathEnv: '/usr/bin:/opt/mmcut',
      );
      expect(
        paths,
        [
          '/opt/mmcut/ffmpeg/ffprobe',
          '/opt/mmcut/ffprobe',
          '/usr/bin/ffprobe',
          '/opt/mmcut/ffprobe',
        ].toSet().toList(),
      );
    });
  });

  group('thumbnail/waveform arg builders', () {
    test('thumbnail fast-seek, even height scale', () {
      final args = ffmpegThumbnailArgs(
        inputPath: 'in.mkv',
        atSeconds: 2.5,
        outputPath: 'thumb.jpg',
      );
      expect(args, containsAllInOrder(['-ss', '2.500', '-i', 'in.mkv']));
      expect(args, contains('scale=320:-2'));
      expect(args.last, 'thumb.jpg');
    });

    test('waveform showwavespic', () {
      final args = ffmpegWaveformArgs(
        inputPath: 'in.mp3',
        outputPath: 'wave.png',
      );
      expect(args.join(' '), contains('showwavespic=s=1200x240'));
    });
  });

  group('ProcessFfmpegExportExecutor (fake runner)', () {
    late Directory temp;
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('mmcut-export-test');
    });
    tearDown(() async {
      await temp.delete(recursive: true);
    });

    test('success: progress fractions, verified output, args shaped', () async {
      final output = '${temp.path}/out.mp4';
      List<String>? seenArgs;
      final executor = ProcessFfmpegExportExecutor(
        ffmpegPathOverride: '/fake/ffmpeg',
        starter: (exe, args) async {
          seenArgs = args;
          await File(output).writeAsBytes([1, 2, 3]);
          return FakeProcessHandle(
            stdout: [
              'frame=15',
              'out_time_us=500000',
              'progress=continue',
              'frame=30',
              'out_time_us=1000000',
              'progress=end',
            ],
            exit: 0,
          );
        },
      );
      final events = await executor.run([
        'ffmpeg',
        '-y',
        '-i',
        'in.mp4',
        output,
      ], totalDurationSeconds: 2).toList();
      expect(
        seenArgs,
        containsAllInOrder(['-nostats', '-progress', 'pipe:1', output]),
      );
      expect(seenArgs, isNot(contains('ffmpeg')));
      expect(events.first.fraction, 0.25);
      expect(events.last.state, ExportState.completed);
      expect(events.last.fraction, 1);
      expect(events.last.outputPath, output);
    });

    test('missing ffmpeg: failed state with install guidance', () async {
      final executor = ProcessFfmpegExportExecutor(
        locator: FfmpegLocator(userFfmpegPath: '/nonexistent/ffmpeg'),
      );
      // Force PATH lookup to miss by pointing user path nowhere is not
      // enough (PATH may have ffmpeg), so use override-free locator in
      // an environment-independent way: check message shape only when
      // truly unavailable.
      if (!executor.isAvailable) {
        final events = await executor.run(['ffmpeg', '-y', 'out.mp4']).toList();
        expect(events.single.state, ExportState.failed);
        expect(events.single.message, contains('ffmpeg.org'));
        expect(events.single.message, contains('nothing was exported'));
      } else {
        // This machine has ffmpeg on PATH: availability is the point.
        expect(executor.statusLabel, contains('FFmpeg found'));
      }
    });

    test('non-zero exit: failed with stderr tail, no fake success', () async {
      final executor = ProcessFfmpegExportExecutor(
        ffmpegPathOverride: '/fake/ffmpeg',
        starter: (exe, args) async => FakeProcessHandle(
          stdout: const [],
          stderr: const ['Unknown encoder libx264'],
          exit: 1,
        ),
      );
      final events = await executor.run([
        'ffmpeg',
        '-y',
        '-i',
        'in.mp4',
        '${temp.path}/out.mp4',
      ]).toList();
      expect(events.single.state, ExportState.failed);
      expect(events.single.message, contains('exit 1'));
      expect(events.single.message, contains('Unknown encoder'));
    });

    test('exit 0 but no output file: failed, not completed', () async {
      final executor = ProcessFfmpegExportExecutor(
        ffmpegPathOverride: '/fake/ffmpeg',
        starter: (exe, args) async =>
            FakeProcessHandle(stdout: const [], exit: 0),
      );
      final events = await executor.run([
        'ffmpeg',
        '-y',
        '-i',
        'in.mp4',
        '${temp.path}/missing.mp4',
      ]).toList();
      expect(events.single.state, ExportState.failed);
      expect(events.single.message, contains('no output'));
    });

    test('cancel kills process and reports cancelled', () async {
      late FakeProcessHandle handle;
      final executor = ProcessFfmpegExportExecutor(
        ffmpegPathOverride: '/fake/ffmpeg',
        starter: (exe, args) async {
          handle = FakeProcessHandle(
            stdout: const ['out_time_us=100000', 'progress=continue'],
            exit: 0,
            hangUntilKill: true,
          );
          return handle;
        },
      );
      final eventsFuture = executor.run([
        'ffmpeg',
        '-y',
        '-i',
        'in.mp4',
        '${temp.path}/out.mp4',
      ], totalDurationSeconds: 10).toList();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await executor.cancel();
      final events = await eventsFuture;
      expect(handle.killed, isTrue);
      expect(events.last.state, ExportState.cancelled);
    });

    test('concurrent run refused', () async {
      final executor = ProcessFfmpegExportExecutor(
        ffmpegPathOverride: '/fake/ffmpeg',
        starter: (exe, args) async =>
            FakeProcessHandle(stdout: const [], exit: 0, hangUntilKill: true),
      );
      final first = executor.run(['ffmpeg', '-y', 'a.mp4']).toList();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final second = await executor.run(['ffmpeg', '-y', 'b.mp4']).toList();
      expect(second.single.state, ExportState.failed);
      expect(second.single.message, contains('already running'));
      await executor.cancel();
      await first;
    });
  });

  group('FfprobeMediaProbe (fake runner)', () {
    test('container parser first, ffprobe for MKV', () async {
      var ffprobeCalls = 0;
      final probe = FfprobeMediaProbe(
        fallback: const UnavailableMediaProbe(),
        ffprobePathOverride: '/fake/ffprobe',
        starter: (exe, args) async {
          ffprobeCalls++;
          expect(args, contains('-show_format'));
          return FakeProcessHandle(
            stdout: const [
              '{"format":{"format_name":"matroska","duration":"42.5"}}',
            ],
            exit: 0,
          );
        },
      );
      final duration = await probe.probeDurationSeconds(
        MediaSource(path: '/tmp/movie.mkv'),
      );
      expect(duration, 42.5);
      expect(ffprobeCalls, 1);
    });

    test('ffprobe failure returns null, never guesses', () async {
      final probe = FfprobeMediaProbe(
        fallback: const UnavailableMediaProbe(),
        ffprobePathOverride: '/fake/ffprobe',
        starter: (exe, args) async =>
            FakeProcessHandle(stdout: const [], exit: 1),
      );
      expect(
        await probe.probeDurationSeconds(MediaSource(path: '/tmp/x.mp3')),
        isNull,
      );
    });
  });

  test('UnavailableExportExecutor fails honestly (web)', () async {
    const executor = UnavailableExportExecutor();
    expect(executor.isAvailable, isFalse);
    final events = await executor.run(['ffmpeg', 'out.mp4']).toList();
    expect(events.single.state, ExportState.failed);
  });
}
