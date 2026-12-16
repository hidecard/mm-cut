/// Native diagnostics runner: actually execs each sidecar with a
/// harmless probe (--help / -version) so link errors like Android
/// CANNOT LINK show up here, not mid-export.
library;

import 'dart:io';

import 'app_paths.dart';
import 'diagnostics.dart';
import 'model_manager.dart';
import 'sidecar.dart';
import 'sidecar_io.dart';

typedef ProbeRunner =
    Future<({int exitCode, String output})> Function(
      String exe,
      List<String> args,
    );

Future<({int exitCode, String output})> _runProbe(
  String exe,
  List<String> args,
) async {
  final result = await Process.run(exe, args).timeout(
    const Duration(seconds: 8),
    onTimeout: () => throw StateError('timed out after 8s'),
  );
  return (
    exitCode: result.exitCode,
    output: '${result.stdout}\n${result.stderr}',
  );
}

const _probeArgs = <SidecarTool, List<String>>{
  SidecarTool.ffmpeg: ['-version'],
  SidecarTool.ffprobe: ['-version'],
  SidecarTool.whisperCli: ['--help'],
  SidecarTool.mattingRunner: ['--help'],
  SidecarTool.ttsRunner: ['--help'],
  SidecarTool.asrRunner: ['--help'],
};

/// A probe "runs" when the process starts and answers — ONNX
/// sidecars print usage and exit 2 on --help, which still proves
/// the binary loads and links. Linker failures surface as a
/// ProcessException or exit 126/127 with CANNOT LINK text.
bool probeRan(int exitCode, String output) {
  final lower = output.toLowerCase();
  if (lower.contains('cannot link') ||
      lower.contains('cannot locate symbol') ||
      lower.contains('no such file')) {
    return false;
  }
  return exitCode == 0 || output.trim().isNotEmpty;
}

Future<DiagnosticsReport> runDiagnostics({
  SidecarLocator? locator,
  LocalModelManager? models,
  ProbeRunner probe = _runProbe,
  String? storageDir,
}) async {
  final loc = locator ?? SidecarLocator();
  final checks = <DiagnosticCheck>[];

  checks.add(
    DiagnosticCheck(
      name: 'Platform',
      ok: true,
      detail: '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    ),
  );

  String? ffmpegPath;
  for (final tool in SidecarTool.values) {
    final path = loc.locate(tool);
    if (tool == SidecarTool.ffmpeg) ffmpegPath = path;
    if (path == null) {
      checks.add(
        DiagnosticCheck(
          name: tool.label,
          ok: false,
          detail: 'not found (${tool.androidLibName} / ${tool.binaryName})',
        ),
      );
      continue;
    }
    try {
      final r = await probe(path, _probeArgs[tool]!);
      final ran = probeRan(r.exitCode, r.output);
      checks.add(
        DiagnosticCheck(
          name: tool.label,
          ok: ran,
          detail: '$path · exit ${r.exitCode} · ${firstLine(r.output)}',
        ),
      );
    } catch (e) {
      checks.add(
        DiagnosticCheck(name: tool.label, ok: false, detail: '$path · $e'),
      );
    }
  }

  // FFmpeg filters the export graph depends on.
  if (ffmpegPath != null) {
    try {
      final r = await probe(ffmpegPath, ['-hide_banner', '-filters']);
      const wanted = [
        'drawtext',
        'subtitles',
        'xfade',
        'sidechaincompress',
        'silencedetect',
        'zoompan',
        'afftdn',
      ];
      final present = wanted.where((f) => r.output.contains(' $f ')).toList();
      final missing = wanted.where((f) => !present.contains(f)).toList();
      checks.add(
        DiagnosticCheck(
          name: 'FFmpeg filters',
          ok: missing.isEmpty,
          detail: missing.isEmpty
              ? 'all present: ${present.join(', ')}'
              : 'present: ${present.join(', ')} · missing: '
                    '${missing.join(', ')} (export adapts, text/caption '
                    'burn-in may be skipped)',
        ),
      );
      final enc = await probe(ffmpegPath, ['-hide_banner', '-encoders']);
      final encoder = enc.output.contains('libx264')
          ? 'libx264'
          : enc.output.contains('libopenh264')
          ? 'libopenh264'
          : 'mpeg4 (native)';
      checks.add(
        DiagnosticCheck(
          name: 'FFmpeg H.264 encoder',
          ok: true,
          detail: encoder,
        ),
      );
    } catch (e) {
      checks.add(
        DiagnosticCheck(name: 'FFmpeg filters', ok: false, detail: '$e'),
      );
    }
  }

  if (models != null) {
    for (final spec in modelCatalog.where((s) => s.installable)) {
      final path = await models.installedPathOf(spec.id);
      checks.add(
        DiagnosticCheck(
          name: 'Model ${spec.id}',
          ok: path != null,
          detail: path ?? 'not installed (${spec.approxSizeMb} MB download)',
        ),
      );
    }
  }

  final dir = storageDir ?? appSupportDir;
  if (dir != null) {
    var bytes = 0;
    var files = 0;
    try {
      await for (final e in Directory(
        dir,
      ).list(recursive: true, followLinks: false)) {
        if (e is File) {
          files++;
          bytes += await e.length();
          if (files > 20000) break;
        }
      }
      checks.add(
        DiagnosticCheck(
          name: 'App storage',
          ok: true,
          detail:
              '$dir · ${(bytes / 1048576).toStringAsFixed(1)} MB in '
              '$files files',
        ),
      );
    } catch (e) {
      checks.add(
        DiagnosticCheck(name: 'App storage', ok: null, detail: '$dir · $e'),
      );
    }
  } else {
    checks.add(
      const DiagnosticCheck(
        name: 'App storage',
        ok: null,
        detail: 'app support dir unknown in this build',
      ),
    );
  }

  return DiagnosticsReport(checks: checks, generatedAt: DateTime.now());
}
