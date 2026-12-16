import 'dart:async';

import 'auto_caption.dart';
import 'background_remove.dart';
import 'ffmpeg_tools.dart';
import 'export_executor.dart';
import 'model_manager.dart';
import 'models.dart';

/// End-to-end AI job orchestration (pure Dart, injected process/filesystem
/// seams so it is unit-testable with fakes and compiles on web).
///
/// Background removal: FFmpeg frame extraction → ONNX matting sidecar →
/// FFmpeg alpha composite → verified output file the UI puts on the
/// timeline. Auto caption: FFmpeg 16 kHz WAV extraction → whisper.cpp →
/// parsed cues. Every stage is a real local process; when FFmpeg, the
/// sidecar, or the model is missing the job refuses with the exact
/// blocker and never fabricates output.
class AiJobProgress {
  const AiJobProgress(this.stage, [this.fraction]);

  final String stage;

  /// 0..1 across the whole job when stage weights are known.
  final double? fraction;
}

class AiJobCancelled implements Exception {
  const AiJobCancelled();
  @override
  String toString() => 'Cancelled by user.';
}

/// Runs one process to completion, draining both streams, keeping a
/// stderr tail for honest failure messages. [registerHandle] lets the
/// owning job kill the process on cancel.
Future<void> runAiProcess({
  required ProcessStarter starter,
  required String executable,
  required List<String> args,
  required String label,
  required void Function(ProcessHandle? handle) registerHandle,
  required bool Function() isCancelled,
}) async {
  ProcessHandle handle;
  try {
    handle = await starter(executable, args);
  } catch (error) {
    throw StateError('Could not start $label ($executable): $error');
  }
  registerHandle(handle);
  final stderrTail = <String>[];
  final drained = Future.wait([
    handle.stdoutLines.drain<void>(),
    handle.stderrLines.listen((line) {
      stderrTail.add(line);
      if (stderrTail.length > 30) stderrTail.removeAt(0);
    }).asFuture<void>(),
  ]);
  final exit = await handle.exitCode;
  await drained.timeout(const Duration(seconds: 5), onTimeout: () => []);
  registerHandle(null);
  if (isCancelled()) throw const AiJobCancelled();
  if (exit != 0) {
    final lines = stderrTail
        .where((l) => l.trim().isNotEmpty)
        .where((l) => !l.startsWith('ffmpeg version'))
        .where((l) => !l.trimLeft().startsWith('built with'))
        .where((l) => !l.trimLeft().startsWith('configuration:'))
        .toList();
    final tail = lines
        .skip(lines.length > 15 ? lines.length - 15 : 0)
        .join('\n');
    throw StateError(
      '$label failed (exit $exit).${tail.isEmpty ? '' : '\n$tail'}',
    );
  }
}

typedef EnsureDir = Future<void> Function(String path);
typedef FileSize = Future<int> Function(String path);

Future<void> _noopDir(String _) async {}
Future<int> _zeroSize(String _) async => 0;

/// Background-removal execution: extract → matte → composite → verify.
class BackgroundRemoveJob {
  BackgroundRemoveJob({
    required this.ffmpegPath,
    required this.starter,
    required this.matting,
    required this.workDir,
    required this.outputDir,
    this.ensureDir = _noopDir,
    this.fileSize = _zeroSize,
    this.ffmpegMissingMessage =
        'FFmpeg not found — background removal needs FFmpeg to extract '
        'frames and composite. Install it or set MM_CUT_FFMPEG '
        '(see docs/building.md).',
  });

  /// Located FFmpeg path, or null when not found.
  final String? ffmpegPath;
  final ProcessStarter starter;
  final MattingRunner matting;

  /// Scratch dir for frames/mattes; output dir for the composited clip.
  final String workDir;
  final String outputDir;
  final EnsureDir ensureDir;
  final FileSize fileSize;
  final String ffmpegMissingMessage;

  ProcessHandle? _running;
  bool _cancelRequested = false;
  bool _busy = false;

  bool get isAvailable => ffmpegPath != null && matting.isAvailable;
  bool get isRunning => _busy;

  String get statusLabel =>
      ffmpegPath == null ? ffmpegMissingMessage : matting.statusLabel;

  /// Why a run cannot start, or null when it can.
  String? blocker({required ModelManager models, required List<Clip> clips}) {
    final base = backgroundRemoveBlocker(
      models: models,
      runner: matting,
      clips: clips,
    );
    if (base != null) return base;
    if (ffmpegPath == null) return ffmpegMissingMessage;
    return null;
  }

  Future<void> cancel() async {
    _cancelRequested = true;
    _running?.kill();
    final runner = matting;
    if (runner is ProcessMattingRunner) runner.cancel();
  }

  /// Run the full pipeline for [clip]; returns the verified output path.
  /// Transparent style writes ProRes 4444 `.mov`, blur/color write MP4.
  Future<String> run({
    required Clip clip,
    required String modelPath,
    required BackgroundStyle style,
    required int width,
    required int height,
    int fps = 30,
    void Function(AiJobProgress progress)? onProgress,
  }) async {
    if (_busy) throw StateError('Background removal is already running.');
    final ffmpeg = ffmpegPath;
    if (ffmpeg == null) throw StateError(ffmpegMissingMessage);
    if (!matting.isAvailable) throw StateError(matting.statusLabel);
    if (clip.isDemo) {
      throw StateError('Demo clips have no real video. Import a real video.');
    }
    _busy = true;
    _cancelRequested = false;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final framesDir = '$workDir/frames-$stamp';
    final mattesDir = '$workDir/mattes-$stamp';
    final ext = style == BackgroundStyle.transparent ? 'mov' : 'mp4';
    final outputPath = '$outputDir/mm-cut-bg-removed-$stamp.$ext';
    try {
      await ensureDir(framesDir);
      await ensureDir(mattesDir);
      await ensureDir(outputDir);
      onProgress?.call(const AiJobProgress('Extracting frames…', 0.05));
      await runAiProcess(
        starter: starter,
        executable: ffmpeg,
        args: frameExtractionPlan(
          clip,
          outputPattern: '$framesDir/frame_%06d.png',
          fps: fps,
        ),
        label: 'FFmpeg frame extraction',
        registerHandle: (h) => _running = h,
        isCancelled: () => _cancelRequested,
      );
      if (_cancelRequested) throw const AiJobCancelled();
      onProgress?.call(
        const AiJobProgress('Removing background on-device…', 0.35),
      );
      await matting.matte(
        modelPath: modelPath,
        inputDir: framesDir,
        outputDir: mattesDir,
        onProgress: (stage) => onProgress?.call(AiJobProgress(stage, 0.35)),
      );
      if (_cancelRequested) throw const AiJobCancelled();
      onProgress?.call(AiJobProgress('Compositing over ${style.label}…', 0.8));
      await runAiProcess(
        starter: starter,
        executable: ffmpeg,
        args: adaptArgsForEncoders(
          alphaCompositePlan(
            clip,
            mattePattern: '$mattesDir/frame_%06d.png',
            style: style,
            outputPath: outputPath,
            width: width,
            height: height,
            fps: fps,
          ),
          const {},
        ),
        label: 'FFmpeg composite',
        registerHandle: (h) => _running = h,
        isCancelled: () => _cancelRequested,
      );
      final size = await fileSize(outputPath);
      if (size <= 0) {
        throw StateError(
          'Composite produced no output at $outputPath — '
          'treating this as a failed job, not a removed background.',
        );
      }
      onProgress?.call(const AiJobProgress('Background removed.', 1));
      return outputPath;
    } finally {
      _busy = false;
      _running = null;
    }
  }
}

/// Auto-caption execution: FFmpeg WAV extraction → whisper → cues.
class AutoCaptionJob {
  AutoCaptionJob({
    required this.ffmpegPath,
    required this.starter,
    required this.whisper,
    this.freecoco,
    required this.wavPath,
    this.ensureDir = _noopDir,
    this.fileSize = _zeroSize,
    this.ffmpegMissingMessage =
        'FFmpeg not found — auto caption needs FFmpeg to extract audio. '
        'Install it or set MM_CUT_FFMPEG (see docs/building.md).',
  });

  final String? ffmpegPath;
  final ProcessStarter starter;
  final WhisperRunner whisper;

  /// freecoco Burmese ASR runner; null/unavailable keeps Whisper path.
  final ProcessFreecocoRunner? freecoco;

  /// Where the extracted 16 kHz WAV is written before transcription.
  final String wavPath;
  final EnsureDir ensureDir;
  final FileSize fileSize;
  final String ffmpegMissingMessage;

  ProcessHandle? _running;
  bool _cancelRequested = false;
  bool _busy = false;

  bool get isAvailable =>
      ffmpegPath != null &&
      (whisper.isAvailable || (freecoco?.isAvailable ?? false));
  bool get isRunning => _busy;

  String get statusLabel =>
      ffmpegPath == null ? ffmpegMissingMessage : whisper.statusLabel;

  String? blocker({
    required ModelManager models,
    required List<Clip> clips,
    String modelId = freecocoModelId,
  }) {
    if (modelId == freecocoModelId && !(freecoco?.isAvailable ?? false)) {
      return 'Burmese ASR runner (mm-cut-asr) not found — update the '
          'app or set MM_CUT_ASR_RUNNER.';
    }
    final base = autoCaptionBlocker(
      models: models,
      runner: modelId == freecocoModelId ? const _AvailableRunner() : whisper,
      clips: clips,
      modelId: modelId,
    );
    if (base != null) return base;
    if (ffmpegPath == null) return ffmpegMissingMessage;
    return null;
  }

  Future<void> cancel() async {
    _cancelRequested = true;
    _running?.kill();
    final runner = whisper;
    if (runner is ProcessWhisperRunner) runner.cancel();
    freecoco?.cancel();
  }

  /// Extract timeline audio, transcribe on-device, return real cues.
  Future<List<CaptionCue>> run({
    required List<Clip> clips,
    required String modelPath,
    required CaptionLanguage language,
    String modelId = freecocoModelId,
    String? vocabPath,
    void Function(AiJobProgress progress)? onProgress,
  }) async {
    if (_busy) throw StateError('Auto caption is already running.');
    final ffmpeg = ffmpegPath;
    if (ffmpeg == null) throw StateError(ffmpegMissingMessage);
    final useFreecoco = modelId == freecocoModelId;
    if (useFreecoco) {
      if (!(freecoco?.isAvailable ?? false)) {
        throw StateError('Burmese ASR runner (mm-cut-asr) not found.');
      }
      if (vocabPath == null) {
        throw StateError('freecoco vocabulary pack not installed.');
      }
    } else if (!whisper.isAvailable) {
      throw StateError(whisper.statusLabel);
    }
    _busy = true;
    _cancelRequested = false;
    try {
      final slash = wavPath.lastIndexOf('/');
      if (slash > 0) await ensureDir(wavPath.substring(0, slash));
      onProgress?.call(const AiJobProgress('Extracting audio…', 0.1));
      await runAiProcess(
        starter: starter,
        executable: ffmpeg,
        args: audioExtractionPlan(clips, wavPath),
        label: 'FFmpeg audio extraction',
        registerHandle: (h) => _running = h,
        isCancelled: () => _cancelRequested,
      );
      if (await fileSize(wavPath) <= 0) {
        throw StateError(
          'Audio extraction produced no WAV at $wavPath — '
          'nothing to transcribe.',
        );
      }
      if (_cancelRequested) throw const AiJobCancelled();
      onProgress?.call(const AiJobProgress('Transcribing on-device…', 0.4));
      final cues = useFreecoco
          ? await freecoco!.transcribe(
              modelPath: modelPath,
              vocabPath: vocabPath!,
              wavPath: wavPath,
              onProgress: (stage) =>
                  onProgress?.call(AiJobProgress(stage, 0.4)),
            )
          : await whisper.transcribe(
              modelPath: modelPath,
              wavPath: wavPath,
              language: language,
              onProgress: (stage) =>
                  onProgress?.call(AiJobProgress(stage, 0.4)),
            );
      if (_cancelRequested) throw const AiJobCancelled();
      onProgress?.call(const AiJobProgress('Captions generated.', 1));
      return cues;
    } finally {
      _busy = false;
      _running = null;
    }
  }
}

/// Runner placeholder when freecoco availability was already checked.
class _AvailableRunner implements WhisperRunner {
  const _AvailableRunner();
  @override
  bool get isAvailable => true;
  @override
  String get statusLabel => 'Burmese ASR runner available.';
  @override
  Future<List<CaptionCue>> transcribe({
    required String modelPath,
    required String wavPath,
    required CaptionLanguage language,
    void Function(String stage)? onProgress,
  }) async => throw StateError(statusLabel);
}
