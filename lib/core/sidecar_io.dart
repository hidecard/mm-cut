/// Native sidecar location + runner wiring (dart:io).
///
/// [SidecarLocator] resolves every sidecar tool through the unified
/// candidate order in `sidecar.dart`. The `create*Runner` factories
/// return the real process-backed runner when the binary is found and
/// the honest unavailable runner (with the exact env var to set) when
/// it is not — so Generate buttons enable automatically once a
/// sidecar is bundled or installed, with no code change.
library;

import 'dart:io';
import 'dart:typed_data';

import 'ai_jobs.dart';
import 'ai_voice.dart';
import 'auto_caption.dart';
import 'background_remove.dart';
import 'export_executor.dart';
import 'ffmpeg_export_executor_io.dart';
import 'models.dart';
import 'silence_cut.dart';
import 'sidecar.dart';

/// Locates sidecar binaries on this machine. All inputs are
/// injectable so gating transitions are unit-testable without
/// touching the real filesystem or environment.

/// Android `nativeLibraryDir` from the platform channel (set once in
/// `main()`); null on desktop / when the channel is unavailable.
String? androidNativeLibraryDir;

class SidecarLocator {
  SidecarLocator({
    Map<String, String>? environment,
    String? executableDir,
    bool? isWindows,
    bool Function(String path)? fileExists,
    Map<SidecarTool, String> userPaths = const {},
    String? nativeLibraryDir,
  }) : _nativeLibraryDir = nativeLibraryDir,
       _environment = environment ?? Platform.environment,
       _executableDir =
           executableDir ?? File(Platform.resolvedExecutable).parent.path,
       _isWindows = isWindows ?? Platform.isWindows,
       _fileExists = fileExists ?? ((path) => File(path).existsSync()),
       _userPaths = userPaths;

  final Map<String, String> _environment;
  final String _executableDir;
  final bool _isWindows;
  final bool Function(String path) _fileExists;
  final Map<SidecarTool, String> _userPaths;
  final String? _nativeLibraryDir;

  final Map<SidecarTool, String?> _cache = {};

  /// Resolved path for [tool], or null when no candidate exists.
  String? locate(SidecarTool tool) {
    if (_cache.containsKey(tool)) return _cache[tool];
    final candidates = sidecarCandidatePaths(
      tool: tool,
      isWindows: _isWindows,
      userPath: _userPaths[tool],
      envPath: _environment[tool.envVar],
      sidecarDir: _environment[sidecarDirEnvVar],
      executableDir: _executableDir,
      nativeLibraryDir: _nativeLibraryDir ?? androidNativeLibraryDir,
      pathEnv: _environment['PATH'],
    );
    String? found;
    for (final candidate in candidates) {
      try {
        if (_fileExists(candidate)) {
          found = candidate;
          break;
        }
      } catch (_) {
        // Unreadable candidate: keep looking.
      }
    }
    _cache[tool] = found;
    return found;
  }

  bool isAvailable(SidecarTool tool) => locate(tool) != null;
}

/// Whisper runner: real whisper-cli process when located.
WhisperRunner createWhisperRunner(
  SidecarLocator locator, {
  ProcessStarter starter = ioProcessStarter,
  Future<String> Function(String path)? readTextFile,
  String? tempDirPath,
}) {
  final exe = locator.locate(SidecarTool.whisperCli);
  if (exe == null) {
    return UnavailableWhisperRunner(
      sidecarNotFoundMessage(SidecarTool.whisperCli),
    );
  }
  final dir = tempDirPath ?? Directory.systemTemp.path;
  return ProcessWhisperRunner(
    executable: exe,
    starter: starter,
    readTextFile: readTextFile ?? ((path) => File(path).readAsString()),
    tempWavPath: '$dir/mm-cut-caption.wav',
    tempOutputBasePath: '$dir/mm-cut-transcript',
  );
}

/// freecoco Burmese ASR runner when located.
ProcessFreecocoRunner? createFreecocoRunner(
  SidecarLocator locator, {
  ProcessStarter starter = ioProcessStarter,
  String? tempDirPath,
}) {
  final exe = locator.locate(SidecarTool.asrRunner);
  if (exe == null) return null;
  final dir = tempDirPath ?? Directory.systemTemp.path;
  return ProcessFreecocoRunner(
    executable: exe,
    starter: starter,
    readTextFile: (path) => File(path).readAsString(),
    outputJsonPath: '$dir/mm-cut-asr-segments.json',
  );
}

/// Matting runner: real ONNX sidecar process when located.
MattingRunner createMattingRunner(
  SidecarLocator locator, {
  ProcessStarter starter = ioProcessStarter,
}) {
  final exe = locator.locate(SidecarTool.mattingRunner);
  if (exe == null) {
    return UnavailableMattingRunner(
      sidecarNotFoundMessage(SidecarTool.mattingRunner),
    );
  }
  return ProcessMattingRunner(executable: exe, starter: starter);
}

/// TTS runner: real ONNX sidecar process when located.
TtsRunner createTtsRunner(
  SidecarLocator locator, {
  ProcessStarter starter = ioProcessStarter,
}) {
  final exe = locator.locate(SidecarTool.ttsRunner);
  if (exe == null) {
    return UnavailableTtsRunner(sidecarNotFoundMessage(SidecarTool.ttsRunner));
  }
  return ProcessTtsRunner(executable: exe, starter: starter);
}

/// Timeline thumbnails/waveforms via the located FFmpeg, cached per
/// clip+trim so scrolling the timeline does not re-extract. Returns
/// null (honest placeholder) for demo clips, missing FFmpeg, or any
/// extraction failure.
class FfmpegThumbnailProvider implements ClipThumbnailProvider {
  FfmpegThumbnailProvider({
    SidecarLocator? locator,
    FfmpegThumbnailExtractor? extractor,
    String? cacheDirPath,
  }) : _locator = locator ?? SidecarLocator(),
       _extractor =
           extractor ??
           FfmpegThumbnailExtractor(
             locator: FfmpegLocator(
               userFfmpegPath: (locator ?? SidecarLocator()).locate(
                 SidecarTool.ffmpeg,
               ),
             ),
           ),
       _cacheDirPath = cacheDirPath ?? Directory.systemTemp.path;

  final SidecarLocator _locator;
  final FfmpegThumbnailExtractor _extractor;
  final String _cacheDirPath;

  final Map<String, Future<Uint8List?>> _cache = {};

  @override
  bool get isAvailable => _locator.isAvailable(SidecarTool.ffmpeg);

  String _key(String kind, Clip clip) =>
      '$kind|${clip.sourcePath}|${clip.trimStart.toStringAsFixed(3)}';

  @override
  Future<Uint8List?> thumbnailFor(Clip clip) {
    if (clip.isDemo || !isAvailable) return Future.value(null);
    return _cache.putIfAbsent(_key('thumb', clip), () async {
      final out =
          '$_cacheDirPath/mm-cut-thumb-${clip.id}-${clip.trimStart.round()}.jpg';
      final path = await _extractor.extractThumbnail(
        inputPath: clip.sourcePath,
        atSeconds: clip.trimStart + 0.1,
        outputPath: out,
      );
      return _readBytes(path);
    });
  }

  @override
  Future<Uint8List?> waveformFor(Clip clip) {
    if (clip.isDemo || !isAvailable) return Future.value(null);
    return _cache.putIfAbsent(_key('wave', clip), () async {
      final out = '$_cacheDirPath/mm-cut-wave-${clip.id}.png';
      final path = await _extractor.extractWaveform(
        inputPath: clip.sourcePath,
        outputPath: out,
      );
      return _readBytes(path);
    });
  }

  Future<Uint8List?> _readBytes(String? path) async {
    if (path == null) return null;
    try {
      final bytes = await File(path).readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }
}

Future<void> _ensureDirIo(String path) =>
    Directory(path).create(recursive: true).then((_) {});

Future<int> _fileSizeIo(String path) async {
  final file = File(path);
  return await file.exists() ? file.length() : 0;
}

/// Background-removal job: located FFmpeg + located matting sidecar,
/// scratch/output under the system temp dir. Missing pieces stay
/// honest blockers on the job, never faked.
BackgroundRemoveJob createBackgroundRemoveJob(
  SidecarLocator locator, {
  ProcessStarter starter = ioProcessStarter,
  MattingRunner? matting,
  String? baseDirPath,
}) {
  final base = baseDirPath ?? Directory.systemTemp.path;
  return BackgroundRemoveJob(
    ffmpegPath: locator.locate(SidecarTool.ffmpeg),
    starter: starter,
    matting: matting ?? createMattingRunner(locator, starter: starter),
    workDir: '$base/mm-cut-bg-work',
    outputDir: '$base/mm-cut-output',
    ensureDir: _ensureDirIo,
    fileSize: _fileSizeIo,
    ffmpegMissingMessage: sidecarNotFoundMessage(SidecarTool.ffmpeg),
  );
}

/// Auto-caption job: located FFmpeg extraction + located whisper-cli.
AutoCaptionJob createAutoCaptionJob(
  SidecarLocator locator, {
  ProcessStarter starter = ioProcessStarter,
  WhisperRunner? whisper,
  String? baseDirPath,
}) {
  final base = baseDirPath ?? Directory.systemTemp.path;
  return AutoCaptionJob(
    ffmpegPath: locator.locate(SidecarTool.ffmpeg),
    starter: starter,
    whisper: whisper ?? createWhisperRunner(locator, starter: starter),
    freecoco: createFreecocoRunner(locator, starter: starter),
    wavPath: '$base/mm-cut-caption-audio.wav',
    ensureDir: _ensureDirIo,
    fileSize: _fileSizeIo,
    ffmpegMissingMessage: sidecarNotFoundMessage(SidecarTool.ffmpeg),
  );
}

/// Silence detector: real FFmpeg `silencedetect` when located.
SilenceDetector createSilenceDetector(
  SidecarLocator locator, {
  ProcessStarter starter = ioProcessStarter,
}) {
  final exe = locator.locate(SidecarTool.ffmpeg);
  if (exe == null) {
    return UnavailableSilenceDetector(
      sidecarNotFoundMessage(SidecarTool.ffmpeg),
    );
  }
  return ProcessSilenceDetector(ffmpegPath: exe, starter: starter);
}
