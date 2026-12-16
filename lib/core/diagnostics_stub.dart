/// Web diagnostics: browsers cannot exec sidecars, so report that
/// honestly instead of pretending checks ran.
library;

import 'diagnostics.dart';
import 'model_manager.dart';

Future<DiagnosticsReport> runDiagnostics({
  Object? locator,
  LocalModelManager? models,
  Object? probe,
  String? storageDir,
}) async {
  final checks = <DiagnosticCheck>[
    const DiagnosticCheck(
      name: 'Platform',
      ok: null,
      detail: 'web — sidecars need the Android/desktop app',
    ),
  ];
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
  return DiagnosticsReport(checks: checks, generatedAt: DateTime.now());
}
