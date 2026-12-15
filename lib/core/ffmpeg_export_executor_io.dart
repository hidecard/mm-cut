/// Native FFmpeg export execution (dart:io).
///
/// Locates an FFmpeg binary (user path → `MM_CUT_FFMPEG` env → bundled
/// sidecar next to the executable → PATH), runs the core-generated
/// export plan as a real process, streams real progress from
/// `-progress pipe:1`, supports cancellation, and verifies the output
/// file exists and is non-empty before reporting success. A missing
/// binary or a non-zero exit is a failed state with the FFmpeg stderr
/// tail — never a faked success.
///
/// Windows/Linux packages bundle the BtbN LGPL static FFmpeg build
/// (no libx264); export args adapt to libopenh264/mpeg4 when the
/// located binary lacks libx264. Android bundles an LGPL FFmpeg
/// cross-built in CI as jniLibs `libffmpeg.so`/`libffprobe.so`
/// (native mpeg4/aac; no drawtext/subtitles — those steps drop
/// with a warning, see adaptArgsForFilters). macOS uses a
/// user-installed FFmpeg for now — see docs/building.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'export_executor.dart';
import 'ffmpeg_tools.dart';
import 'sidecar.dart';
import 'sidecar_io.dart' show androidNativeLibraryDir;

/// Locates FFmpeg-family binaries through the unified sidecar
/// candidate order (`sidecar.dart`): user path, env override,
/// `MM_CUT_SIDECAR_DIR`, bundled `sidecars/` (legacy `ffmpeg/`),
/// then PATH.
class FfmpegLocator {
  FfmpegLocator({this.userFfmpegPath, this.userFfprobePath});

  /// Explicit user-configured paths (settings), highest priority.
  final String? userFfmpegPath;
  final String? userFfprobePath;

  final Map<String, String?> _cache = {};

  /// Resolved path for [name] (`ffmpeg`/`ffprobe`), or null.
  String? locate(String name) {
    if (_cache.containsKey(name)) return _cache[name];
    final tool = name == 'ffprobe' ? SidecarTool.ffprobe : SidecarTool.ffmpeg;
    final candidates = sidecarCandidatePaths(
      tool: tool,
      isWindows: Platform.isWindows,
      userPath: name == 'ffmpeg' ? userFfmpegPath : userFfprobePath,
      envPath: Platform.environment[tool.envVar],
      sidecarDir: Platform.environment[sidecarDirEnvVar],
      executableDir: File(Platform.resolvedExecutable).parent.path,
      nativeLibraryDir: androidNativeLibraryDir,
      pathEnv: Platform.environment['PATH'],
    );
    String? found;
    for (final candidate in candidates) {
      try {
        if (File(candidate).existsSync()) {
          found = candidate;
          break;
        }
      } catch (_) {
        // Unreadable candidate: keep looking.
      }
    }
    _cache[name] = found;
    return found;
  }
}

class _IoProcessHandle implements ProcessHandle {
  _IoProcessHandle(this._process);
  final Process _process;

  @override
  Stream<String> get stdoutLines =>
      _process.stdout.transform(utf8.decoder).transform(const LineSplitter());

  @override
  Stream<String> get stderrLines =>
      _process.stderr.transform(utf8.decoder).transform(const LineSplitter());

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  bool kill() => _process.kill(ProcessSignal.sigterm);
}

/// Default [ProcessStarter] backed by `dart:io`.
Future<ProcessHandle> ioProcessStarter(
  String executable,
  List<String> args,
) async => _IoProcessHandle(await Process.start(executable, args));

class ProcessFfmpegExportExecutor implements ExportExecutor {
  ProcessFfmpegExportExecutor({
    FfmpegLocator? locator,
    ProcessStarter starter = ioProcessStarter,
    String? ffmpegPathOverride,
    Future<Set<String>> Function(String ffmpeg)? encoderProbe,
    Future<Set<String>> Function(String ffmpeg)? filterProbe,
  }) : _locator = locator ?? FfmpegLocator(),
       _starter = starter,
       _ffmpegPathOverride = ffmpegPathOverride,
       _encoderProbe = encoderProbe ?? _probeEncoders,
       _filterProbe = filterProbe ?? _probeFilters;

  final FfmpegLocator _locator;
  final ProcessStarter _starter;

  /// Test seam: pretend this path is the located binary (fake runner).
  final String? _ffmpegPathOverride;
  final Future<Set<String>> Function(String ffmpeg) _encoderProbe;
  final Future<Set<String>> Function(String ffmpeg) _filterProbe;
  Set<String>? _encoders;
  Set<String>? _filters;

  /// Real `ffmpeg -encoders` probe (cached). Bundled LGPL builds lack
  /// libx264; the export args adapt instead of failing (see
  /// adaptArgsForEncoders). Probe failure = assume libx264 (old
  /// behaviour, FFmpeg reports the real error if wrong).
  static Future<Set<String>> _probeEncoders(String ffmpeg) async {
    try {
      final res = await Process.run(ffmpeg, ['-hide_banner', '-encoders']);
      return parseFfmpegEncoders('${res.stdout}');
    } catch (_) {
      return const {'libx264'};
    }
  }

  /// Real `ffmpeg -filters` probe (cached). Probe failure = assume
  /// drawtext/subtitles exist (old behaviour).
  static Future<Set<String>> _probeFilters(String ffmpeg) async {
    try {
      final res = await Process.run(ffmpeg, ['-hide_banner', '-filters']);
      return parseFfmpegFilters('${res.stdout}');
    } catch (_) {
      return const {'drawtext', 'subtitles'};
    }
  }

  ProcessHandle? _running;
  bool _cancelRequested = false;

  String? get _ffmpegPath => _ffmpegPathOverride ?? _locator.locate('ffmpeg');

  @override
  bool get isAvailable => _ffmpegPath != null;

  @override
  String get statusLabel {
    final path = _ffmpegPath;
    return path != null
        ? 'FFmpeg found: $path'
        : 'FFmpeg not found — install it or set MM_CUT_FFMPEG '
              '(see docs/building.md).';
  }

  @override
  Future<void> cancel() async {
    _cancelRequested = true;
    _running?.kill();
  }

  @override
  Stream<ExportProgress> run(
    List<String> ffmpegArgs, {
    double? totalDurationSeconds,
  }) async* {
    if (_running != null) {
      yield const ExportProgress(
        fraction: null,
        message: 'An export is already running.',
        state: ExportState.failed,
      );
      return;
    }
    final ffmpeg = _ffmpegPath;
    if (ffmpeg == null) {
      yield ExportProgress(
        fraction: null,
        message: ffmpegNotFoundMessage('ffmpeg'),
        state: ExportState.failed,
      );
      return;
    }
    // Plan args start with the literal 'ffmpeg'; the located binary
    // replaces it. The last arg is the output path.
    final args = List<String>.of(ffmpegArgs);
    if (args.isNotEmpty && args.first == 'ffmpeg') args.removeAt(0);
    if (args.isEmpty) {
      yield const ExportProgress(
        fraction: null,
        message: 'Export plan is empty — nothing to run.',
        state: ExportState.failed,
      );
      return;
    }
    _encoders ??= await _encoderProbe(ffmpeg);
    _filters ??= await _filterProbe(ffmpeg);
    final adapted = adaptArgsForFilters(
      adaptArgsForEncoders(args, _encoders!),
      _filters!,
    );
    args
      ..clear()
      ..addAll(adapted.args);
    if (adapted.dropped.isNotEmpty) {
      yield ExportProgress(
        fraction: 0,
        message:
            'Note: this FFmpeg has no ${adapted.dropped.join('/')} '
            'filter — text/sticker overlays or caption burn-in are '
            'skipped in this export. ကျန်တာ ပုံမှန် export လုပ်မယ်။',
      );
    }
    final outputPath = args.last;
    // Real machine-readable progress on stdout; keep stderr for errors.
    args.insertAll(args.length - 1, ['-nostats', '-progress', 'pipe:1']);

    _cancelRequested = false;
    ProcessHandle handle;
    try {
      handle = await _starter(ffmpeg, args);
    } catch (error) {
      yield ExportProgress(
        fraction: null,
        message: 'Could not start FFmpeg ($ffmpeg): $error',
        state: ExportState.failed,
      );
      return;
    }
    _running = handle;

    final controller = StreamController<ExportProgress>();
    final parser = FfmpegProgressParser();
    final stderrTail = <String>[];
    var lastFraction = 0.0;

    final stdoutDone = Completer<void>();
    final stderrDone = Completer<void>();
    final stdoutSub = handle.stdoutLines.listen(
      (line) {
        final sample = parser.addLine(line);
        if (sample == null || controller.isClosed) return;
        final fraction = sample.fractionOf(totalDurationSeconds);
        if (fraction != null && fraction > lastFraction) {
          lastFraction = fraction;
        }
        controller.add(
          ExportProgress(
            fraction: fraction == null ? null : lastFraction,
            message:
                'Exporting… ${sample.outTimeSeconds.toStringAsFixed(1)}s'
                '${sample.speed != null ? ' at ${sample.speed!.toStringAsFixed(1)}x' : ''}',
            elapsedSeconds: sample.outTimeSeconds,
          ),
        );
      },
      onError: (_) {},
      onDone: stdoutDone.complete,
    );
    final stderrSub = handle.stderrLines.listen(
      (line) {
        stderrTail.add(line);
        if (stderrTail.length > 30) stderrTail.removeAt(0);
      },
      onError: (_) {},
      onDone: stderrDone.complete,
    );

    unawaited(() async {
      int exitCode;
      try {
        exitCode = await handle.exitCode;
      } catch (error) {
        exitCode = -1;
        stderrTail.add('$error');
      }
      // exitCode can complete before buffered stdout/stderr lines are
      // delivered; wait for both streams to drain so no progress
      // sample or error line is lost.
      await Future.wait([
        stdoutDone.future,
        stderrDone.future,
      ]).timeout(const Duration(seconds: 5), onTimeout: () => []);
      await stdoutSub.cancel();
      await stderrSub.cancel();
      _running = null;
      if (controller.isClosed) return;
      if (_cancelRequested) {
        controller.add(
          const ExportProgress(
            fraction: null,
            message:
                'Export cancelled. The partial file, if any, '
                'is not a finished video.',
            state: ExportState.cancelled,
          ),
        );
      } else if (exitCode != 0) {
        final lines = stderrTail
            .where((l) => l.trim().isNotEmpty)
            .where((l) => !l.startsWith('ffmpeg version'))
            .where((l) => !l.trimLeft().startsWith('built with'))
            .where((l) => !l.trimLeft().startsWith('configuration:'))
            .toList();
        final tail = lines
            .skip(lines.length > 15 ? lines.length - 15 : 0)
            .join('\n');
        controller.add(
          ExportProgress(
            fraction: null,
            message:
                'FFmpeg failed (exit $exitCode).'
                '${tail.isEmpty ? '' : '\n$tail'}',
            state: ExportState.failed,
          ),
        );
      } else {
        // Exit 0 is not enough: verify a real, non-empty output file.
        final output = File(outputPath);
        final size = await output.exists() ? await output.length() : 0;
        if (size <= 0) {
          controller.add(
            ExportProgress(
              fraction: null,
              message:
                  'FFmpeg exited cleanly but produced no output at '
                  '$outputPath — treating this as a failed export.',
              state: ExportState.failed,
            ),
          );
        } else {
          controller.add(
            ExportProgress(
              fraction: 1,
              message:
                  'Export complete: $outputPath '
                  '(${(size / 1024).toStringAsFixed(0)} KB)',
              state: ExportState.completed,
              outputPath: outputPath,
              elapsedSeconds: totalDurationSeconds,
            ),
          );
        }
      }
      await controller.close();
    }());

    yield* controller.stream;
  }
}

/// Thumbnail/waveform extraction via the located FFmpeg. Returns the
/// output path on verified success, null otherwise (never fakes an
/// image). UI wiring (timeline thumbnails) is a later step.
class FfmpegThumbnailExtractor {
  FfmpegThumbnailExtractor({
    FfmpegLocator? locator,
    ProcessStarter starter = ioProcessStarter,
  }) : _locator = locator ?? FfmpegLocator(),
       _starter = starter;

  final FfmpegLocator _locator;
  final ProcessStarter _starter;

  Future<String?> extractThumbnail({
    required String inputPath,
    required double atSeconds,
    required String outputPath,
    int width = 320,
  }) => _run(
    ffmpegThumbnailArgs(
      inputPath: inputPath,
      atSeconds: atSeconds,
      outputPath: outputPath,
      width: width,
    ),
    outputPath,
  );

  Future<String?> extractWaveform({
    required String inputPath,
    required String outputPath,
    int width = 1200,
    int height = 240,
  }) => _run(
    ffmpegWaveformArgs(
      inputPath: inputPath,
      outputPath: outputPath,
      width: width,
      height: height,
    ),
    outputPath,
  );

  Future<String?> _run(List<String> args, String outputPath) async {
    final ffmpeg = _locator.locate('ffmpeg');
    if (ffmpeg == null) return null;
    try {
      final handle = await _starter(ffmpeg, args);
      // Drain both streams so the process cannot block on a full pipe.
      final drained = Future.wait([
        handle.stdoutLines.drain<void>(),
        handle.stderrLines.drain<void>(),
      ]);
      final exitCode = await handle.exitCode;
      await drained;
      if (exitCode != 0) return null;
      final file = File(outputPath);
      if (!await file.exists() || await file.length() <= 0) return null;
      return outputPath;
    } catch (_) {
      return null;
    }
  }
}
