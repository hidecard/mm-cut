/// Unified sidecar binary location (pure path math, no IO).
///
/// Mm Cut runs its heavy engines as local sidecar processes — FFmpeg,
/// whisper.cpp, and the ONNX matting/TTS runners — so nothing needs an
/// API key or a server. Every tool is located the same way:
///
/// 1. explicit user-configured path
/// 2. per-tool environment override (`MM_CUT_<TOOL>`)
/// 3. `MM_CUT_SIDECAR_DIR` directory (all tools in one folder)
/// 4. bundled sidecar next to the app executable
///    (`<exeDir>/sidecars/<name>`, legacy `<exeDir>/ffmpeg/<name>` for
///    the FFmpeg family, `<exeDir>/<name>`)
/// 5. each directory on PATH
///
/// Existence checks live in `sidecar_io.dart`; this file only builds
/// the ordered candidate list so it is unit-testable on every
/// platform, including web.
library;

import 'dart:typed_data';

import 'models.dart';

/// A sidecar executable Mm Cut knows how to locate.
enum SidecarTool {
  ffmpeg(
    binaryName: 'ffmpeg',
    envVar: 'MM_CUT_FFMPEG',
    label: 'FFmpeg',
    legacySubdir: 'ffmpeg',
    androidLibName: 'libffmpeg.so',
  ),
  ffprobe(
    binaryName: 'ffprobe',
    envVar: 'MM_CUT_FFPROBE',
    label: 'ffprobe',
    legacySubdir: 'ffmpeg',
    androidLibName: 'libffprobe.so',
  ),
  whisperCli(
    binaryName: 'whisper-cli',
    envVar: 'MM_CUT_WHISPER_CLI',
    label: 'Whisper runner (whisper.cpp)',
    // Older whisper.cpp builds named the CLI `main`.
    aliases: ['whisper-cpp'],
    androidLibName: 'libwhisper_cli.so',
  ),
  mattingRunner(
    binaryName: 'mm-cut-matting',
    envVar: 'MM_CUT_MATTING_RUNNER',
    label: 'Matting runner (ONNX)',
    androidLibName: 'libmm_cut_matting.so',
  ),
  ttsRunner(
    binaryName: 'mm-cut-tts',
    envVar: 'MM_CUT_TTS_RUNNER',
    label: 'TTS runner (ONNX)',
    androidLibName: 'libmm_cut_tts.so',
  ),
  asrRunner(
    binaryName: 'mm-cut-asr',
    envVar: 'MM_CUT_ASR_RUNNER',
    label: 'Burmese ASR runner (freecoco ONNX)',
    androidLibName: 'libmm_cut_asr.so',
  );

  const SidecarTool({
    required this.binaryName,
    required this.envVar,
    required this.label,
    this.aliases = const [],
    this.legacySubdir,
    required this.androidLibName,
  });

  /// Canonical executable name without extension.
  final String binaryName;

  /// Environment variable that overrides the binary path.
  final String envVar;

  /// Human-readable name for status messages.
  final String label;

  /// Alternate executable names tried after [binaryName] in each
  /// directory.
  final List<String> aliases;

  /// Extra bundled subdirectory checked for backwards compatibility
  /// (the FFmpeg family shipped under `ffmpeg/` before the unified
  /// `sidecars/` layout).
  final String? legacySubdir;

  /// Android jniLibs name: sidecar executables ship renamed `lib*.so`
  /// under `jniLibs/arm64-v8a/` so install extracts them (with
  /// `extractNativeLibs=true`) into `nativeLibraryDir`, the one
  /// app-owned location Android 10+ lets an untrusted app exec from.
  final String androidLibName;

  List<String> get names => [binaryName, ...aliases];
}

/// Environment variable naming a directory that holds every sidecar.
const String sidecarDirEnvVar = 'MM_CUT_SIDECAR_DIR';

/// Ordered candidate paths for [tool]. Pure path math.
List<String> sidecarCandidatePaths({
  required SidecarTool tool,
  required bool isWindows,
  String? userPath,
  String? envPath,
  String? sidecarDir,
  String? executableDir,
  String? nativeLibraryDir,
  String? pathEnv,
}) {
  final sep = isWindows ? '\\' : '/';
  String join(String dir, String file) =>
      dir.endsWith(sep) || dir.endsWith('/') ? '$dir$file' : '$dir$sep$file';
  String exe(String name) =>
      isWindows && !name.toLowerCase().endsWith('.exe') ? '$name.exe' : name;

  final candidates = <String>[];
  void add(String? path) {
    if (path != null && path.trim().isNotEmpty && !candidates.contains(path)) {
      candidates.add(path);
    }
  }

  void addDir(String? dir) {
    if (dir == null || dir.trim().isEmpty) return;
    for (final name in tool.names) {
      add(join(dir.trim(), exe(name)));
    }
  }

  add(userPath);
  add(envPath);
  addDir(sidecarDir);
  // Android bundled sidecars (jniLibs lib*.so in nativeLibraryDir).
  if (nativeLibraryDir != null && nativeLibraryDir.trim().isNotEmpty) {
    add(join(nativeLibraryDir.trim(), tool.androidLibName));
  }
  if (executableDir != null && executableDir.isNotEmpty) {
    addDir(join(executableDir, 'sidecars'));
    final legacy = tool.legacySubdir;
    if (legacy != null) addDir(join(executableDir, legacy));
    addDir(executableDir);
  }
  if (pathEnv != null) {
    for (final dir in pathEnv.split(isWindows ? ';' : ':')) {
      addDir(dir);
    }
  }
  return candidates;
}

/// Honest, actionable message when a sidecar cannot be found. Shown
/// in the tool panels; the feature stays disabled, never faked.
String sidecarNotFoundMessage(SidecarTool tool) =>
    '${tool.label} not found. Place the ${tool.binaryName} binary in '
    'the sidecars folder next to the app, install it on your PATH, or '
    'set ${tool.envVar} (or $sidecarDirEnvVar) to its location. '
    'See docs/building.md.';

/// Timeline thumbnail/waveform images for a clip, as encoded bytes so
/// the UI can render them on every platform (`Image.memory`).
/// Implementations return null when no real image can be produced
/// (demo clip, FFmpeg missing, extraction failed) — the UI then shows
/// an honest placeholder, never a faked frame.
abstract class ClipThumbnailProvider {
  bool get isAvailable;

  /// One frame near the clip's trim start, or null.
  Future<Uint8List?> thumbnailFor(Clip clip);

  /// Audio waveform image for the clip, or null.
  Future<Uint8List?> waveformFor(Clip clip);
}

/// Web / no-FFmpeg default: no thumbnails, placeholder in the UI.
class UnavailableThumbnailProvider implements ClipThumbnailProvider {
  const UnavailableThumbnailProvider();

  @override
  bool get isAvailable => false;

  @override
  Future<Uint8List?> thumbnailFor(Clip clip) async => null;

  @override
  Future<Uint8List?> waveformFor(Clip clip) async => null;
}
