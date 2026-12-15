import 'export_executor.dart';
import 'model_manager.dart';
import 'models.dart';

/// AI background-removal groundwork: on-device ONNX matting, no API.
///
/// Pipeline (all local): FFmpeg extracts frames from the selected clip
/// → a local ONNX matting runner (u2netp model, pinned in the catalog)
/// produces a per-frame alpha matte → FFmpeg composites the foreground
/// over a transparent / blurred / solid-color background.
///
/// Honesty rules, same as the rest of Mm Cut:
/// - The job refuses when the model is not installed or no matting
///   runner is available, with the exact reason. It never fabricates
///   a matte or a "removed" background.
/// - The u2netp model is pinned + installable (verified download,
///   SHA-256, license — see docs/ai-models.md), but the ONNX runtime
///   sidecar is not bundled yet, so Generate stays honestly disabled
///   until packaging lands.
enum BackgroundStyle {
  transparent('Transparent (alpha)'),
  blur('Blurred background'),
  color('Solid color');

  const BackgroundStyle(this.label);
  final String label;
}

String _num(double v) {
  if (!v.isFinite || v < 0) return '0';
  return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

/// FFmpeg argument list extracting [clip]'s trimmed window as PNG
/// frames (`frame_000001.png`, …) at [fps] for the matting runner.
List<String> frameExtractionPlan(
  Clip clip, {
  required String outputPattern,
  int fps = 30,
}) {
  if (clip.isDemo) {
    throw ArgumentError('Demo clips have no real frames to extract.');
  }
  if (fps < 1 || fps > 60) {
    throw ArgumentError('fps must be 1..60, got $fps.');
  }
  if (clip.duration <= 0) {
    throw ArgumentError('Clip has no usable duration.');
  }
  return [
    '-y',
    '-ss',
    _num(clip.trimStart),
    '-to',
    _num(clip.trimEnd),
    '-i',
    clip.sourcePath,
    '-vf',
    'fps=$fps',
    '-q:v',
    '2',
    outputPattern,
  ];
}

/// Argument list for the ONNX matting sidecar: reads frames from
/// [inputDir], writes same-named grayscale alpha mattes to [outputDir].
List<String> mattingArgs({
  required String modelPath,
  required String inputDir,
  required String outputDir,
}) {
  return ['--model', modelPath, '--input', inputDir, '--output', outputDir];
}

/// FFmpeg argument list compositing [clip] with its alpha matte
/// sequence ([mattePattern], same fps as extraction) over the chosen
/// background. Transparent output uses ProRes 4444 with alpha (`.mov`);
/// blur/color produce a normal H.264 MP4. Audio is copied from the
/// clip's trimmed window when present in the source plan by the caller.
List<String> alphaCompositePlan(
  Clip clip, {
  required String mattePattern,
  required BackgroundStyle style,
  required String outputPath,
  required int width,
  required int height,
  int fps = 30,
  String colorHex = '00B140',
  int blurSigma = 20,
}) {
  if (clip.isDemo) {
    throw ArgumentError('Demo clips have no real video to composite.');
  }
  if (width <= 0 || height <= 0 || width.isOdd || height.isOdd) {
    throw ArgumentError('Width/height must be positive and even.');
  }
  if (!RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(colorHex)) {
    throw ArgumentError('colorHex must be 6 hex digits, got $colorHex.');
  }
  final args = <String>[
    '-y',
    '-ss',
    _num(clip.trimStart),
    '-to',
    _num(clip.trimEnd),
    '-i',
    clip.sourcePath,
    '-framerate',
    '$fps',
    '-i',
    mattePattern,
  ];
  final scale =
      'scale=$width:$height:force_original_aspect_ratio=decrease,'
      'pad=$width:$height:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=$fps';
  final String filter;
  switch (style) {
    case BackgroundStyle.transparent:
      filter =
          '[0:v]$scale[fg0];[1:v]scale=$width:$height,format=gray[matte];'
          '[fg0][matte]alphamerge,format=yuva444p10le[vout]';
      args.addAll([
        '-filter_complex',
        filter,
        '-map',
        '[vout]',
        '-c:v',
        'prores_ks',
        '-profile:v',
        '4444',
        outputPath,
      ]);
    case BackgroundStyle.blur:
      filter =
          '[0:v]$scale,split[bg0][fg0];'
          '[bg0]gblur=sigma=$blurSigma[bg];'
          '[1:v]scale=$width:$height,format=gray[matte];'
          '[fg0][matte]alphamerge[fg];'
          '[bg][fg]overlay=0:0:shortest=1,format=yuv420p[vout]';
      args.addAll([
        '-filter_complex',
        filter,
        '-map',
        '[vout]',
        '-c:v',
        'libx264',
        outputPath,
      ]);
    case BackgroundStyle.color:
      filter =
          'color=c=0x$colorHex:s=${width}x$height:r=$fps[bg];'
          '[0:v]$scale[fg0];'
          '[1:v]scale=$width:$height,format=gray[matte];'
          '[fg0][matte]alphamerge[fg];'
          '[bg][fg]overlay=0:0:shortest=1,format=yuv420p[vout]';
      args.addAll([
        '-filter_complex',
        filter,
        '-map',
        '[vout]',
        '-c:v',
        'libx264',
        outputPath,
      ]);
  }
  return args;
}

/// A local matting runner. Implementations wrap a bundled ONNX
/// runtime sidecar; until one is bundled, [UnavailableMattingRunner]
/// refuses honestly.
abstract class MattingRunner {
  bool get isAvailable;

  /// Human-readable availability, shown in the AI Remove panel.
  String get statusLabel;

  /// Produce alpha mattes for the frames in [inputDir] using the
  /// model at [modelPath]; returns the matte output directory.
  Future<String> matte({
    required String modelPath,
    required String inputDir,
    required String outputDir,
    void Function(String stage)? onProgress,
  });
}

/// Honest default until an ONNX runtime sidecar is bundled and
/// verified per platform (next packaging step; see docs/ai-models.md).
class UnavailableMattingRunner implements MattingRunner {
  const UnavailableMattingRunner([this._status]);

  final String? _status;

  @override
  bool get isAvailable => false;

  @override
  String get statusLabel =>
      _status ??
      'Matting runner not found — model download works, '
          'background removal needs the ONNX sidecar.';

  @override
  Future<String> matte({
    required String modelPath,
    required String inputDir,
    required String outputDir,
    void Function(String stage)? onProgress,
  }) async {
    throw StateError(statusLabel);
  }
}

/// Process-backed matting runner: runs the ONNX sidecar through the
/// injected [ProcessStarter]. The starter is injected so the flow is
/// unit-testable with fakes; native wiring supplies `dart:io`.
class ProcessMattingRunner implements MattingRunner {
  ProcessMattingRunner({required this.executable, required this.starter});

  /// Path to the matting sidecar (bundled or found on PATH).
  final String executable;
  final ProcessStarter starter;

  ProcessHandle? _running;

  /// Kill the running sidecar process, if any.
  void cancel() => _running?.kill();

  @override
  bool get isAvailable => executable.isNotEmpty;

  @override
  String get statusLabel => isAvailable
      ? 'Matting runner: $executable (on-device)'
      : 'Matting runner not found.';

  @override
  Future<String> matte({
    required String modelPath,
    required String inputDir,
    required String outputDir,
    void Function(String stage)? onProgress,
  }) async {
    if (!isAvailable) throw StateError(statusLabel);
    onProgress?.call('Removing background on-device…');
    final handle = await starter(
      executable,
      mattingArgs(
        modelPath: modelPath,
        inputDir: inputDir,
        outputDir: outputDir,
      ),
    );
    _running = handle;
    final stderr = StringBuffer();
    final stderrDone = handle.stderrLines.listen(stderr.write).asFuture<void>();
    final stdoutDone = handle.stdoutLines.drain<void>();
    final exit = await handle.exitCode;
    _running = null;
    await Future.wait([stderrDone, stdoutDone]);
    if (exit != 0) {
      throw StateError(
        'Matting failed (exit $exit): ${stderr.toString().trim()}',
      );
    }
    return outputDir;
  }
}

/// Why a background-removal run cannot start, or null when it can.
String? backgroundRemoveBlocker({
  required ModelManager models,
  required MattingRunner runner,
  required List<Clip> clips,
  String modelId = 'u2netp',
}) {
  if (clips.isEmpty) return 'Add a clip to the timeline first.';
  if (clips.any((c) => c.isDemo)) {
    return 'Demo clips have no real video. Import a real video first.';
  }
  if (models.stateOf(modelId) != ModelState.installed) {
    return 'Install the u2netp matting model first (one-time 5 MB '
        'download, then fully offline).';
  }
  if (!runner.isAvailable) return runner.statusLabel;
  return null;
}
