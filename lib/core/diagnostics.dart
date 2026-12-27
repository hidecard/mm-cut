/// Diagnostics report + one-tap AI pack (pure logic, testable).
///
/// The report is what a user copies into a bug report: every sidecar
/// (found? actually runs?), FFmpeg filters, installed models and
/// storage — honest values only, never guessed.
library;

import 'model_manager.dart';
import 'update_check.dart' as update;

class DiagnosticCheck {
  const DiagnosticCheck({
    required this.name,
    required this.ok,
    required this.detail,
  });

  final String name;

  /// true = works, false = broken/missing, null = cannot tell here.
  final bool? ok;
  final String detail;

  String get mark => ok == null ? '?' : (ok! ? 'OK' : 'FAIL');
}

class DiagnosticsReport {
  const DiagnosticsReport({required this.checks, required this.generatedAt});

  final List<DiagnosticCheck> checks;
  final DateTime generatedAt;

  int get okCount => checks.where((c) => c.ok == true).length;
  int get failCount => checks.where((c) => c.ok == false).length;

  String toText({String appVersion = update.appVersion}) {
    final b = StringBuffer()
      ..writeln('Mm Cut diagnostics v$appVersion')
      ..writeln('Generated: ${generatedAt.toIso8601String()}')
      ..writeln('OK $okCount · FAIL $failCount · total ${checks.length}');
    for (final c in checks) {
      b.writeln('[${c.mark}] ${c.name}: ${c.detail}');
    }
    return b.toString().trimRight();
  }
}

/// First line of process output, trimmed for a report row.
String firstLine(String text, {int max = 140}) {
  for (final line in text.split('\n')) {
    final t = line.trim();
    if (t.isNotEmpty) return t.length > max ? '${t.substring(0, max)}…' : t;
  }
  return '(no output)';
}

/// The recommended AI pack: Burmese captions + background removal +
/// Burmese voice, one tap instead of four separate installs.
const List<String> aiPackModelIds = [
  'freecoco-asr-fp16',
  'freecoco-vocab',
  'u2netp',
  'nara-mini-shoon',
];

int aiPackSizeBytes([List<ModelSpec> catalog = modelCatalog]) {
  var total = 0;
  for (final id in aiPackModelIds) {
    for (final spec in catalog) {
      if (spec.id == id) total += spec.sizeBytes ?? 0;
    }
  }
  return total;
}

class AiPackProgress {
  const AiPackProgress({
    required this.modelId,
    required this.index,
    required this.total,
    required this.fraction,
    required this.done,
  });

  final String modelId;
  final int index;
  final int total;

  /// Overall 0..1 across the whole pack (by bytes when known).
  final double fraction;
  final bool done;
}

/// Installs the AI pack sequentially, skipping models already on
/// disk. Stops at the first failure with that model's real error —
/// earlier models stay installed, retry resumes where it left off.
Future<void> installAiPack(
  LocalModelManager manager, {
  void Function(AiPackProgress progress)? onProgress,
  List<String> modelIds = aiPackModelIds,
}) async {
  final specs = <String, ModelSpec>{for (final s in modelCatalog) s.id: s};
  final totalBytes = modelIds.fold<int>(
    0,
    (sum, id) => sum + (specs[id]?.sizeBytes ?? 0),
  );
  var doneBytes = 0;
  for (var i = 0; i < modelIds.length; i++) {
    final id = modelIds[i];
    final size = specs[id]?.sizeBytes ?? 0;
    void report(double modelFraction, {bool done = false}) {
      final overall = totalBytes > 0
          ? ((doneBytes + size * modelFraction) / totalBytes)
                .clamp(0, 1)
                .toDouble()
          : (i + modelFraction) / modelIds.length;
      onProgress?.call(
        AiPackProgress(
          modelId: id,
          index: i,
          total: modelIds.length,
          fraction: done ? 1 : overall,
          done: done,
        ),
      );
    }

    if (await manager.installedPathOf(id) != null) {
      doneBytes += size;
      report(1);
      continue;
    }
    report(0);
    // Poll the manager's own progress while install runs.
    var finished = false;
    final polling = () async {
      while (!finished) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (finished) break;
        report(manager.progressOf(id) ?? 0);
      }
    }();
    try {
      await manager.install(id);
    } finally {
      finished = true;
      await polling;
    }
    doneBytes += size;
    report(1);
  }
  onProgress?.call(
    AiPackProgress(
      modelId: modelIds.last,
      index: modelIds.length - 1,
      total: modelIds.length,
      fraction: 1,
      done: true,
    ),
  );
}
