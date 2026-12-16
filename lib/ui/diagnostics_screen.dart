/// Diagnostics screen + one-tap AI pack card.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/diagnostics.dart';
import '../core/diagnostics_factory.dart';
import '../core/model_manager.dart';
import '../core/model_manager_factory.dart';

/// One-tap install of the recommended AI pack with sequential
/// progress. Already-installed models are skipped.
class AiPackCard extends StatefulWidget {
  const AiPackCard({super.key, this.modelManager});

  final LocalModelManager? modelManager;

  @override
  State<AiPackCard> createState() => _AiPackCardState();
}

class _AiPackCardState extends State<AiPackCard> {
  late final LocalModelManager _models =
      widget.modelManager ?? createDefaultModelManager();
  bool _checking = true;
  bool _installing = false;
  int _installedCount = 0;
  AiPackProgress? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    var count = 0;
    for (final id in aiPackModelIds) {
      if (await _models.installedPathOf(id) != null) count++;
    }
    if (!mounted) return;
    setState(() {
      _installedCount = count;
      _checking = false;
    });
  }

  Future<void> _install() async {
    setState(() {
      _installing = true;
      _error = null;
      _progress = null;
    });
    try {
      await installAiPack(
        _models,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'AI pack installed — ready offline. '
              'AI အကုန် သုံးလို့ရပြီ။',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyModelInstallError(e));
    } finally {
      if (mounted) setState(() => _installing = false);
      await _refresh();
    }
  }

  String _nameOf(String id) {
    for (final s in modelCatalog) {
      if (s.id == id) return s.displayName;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalMb = (aiPackSizeBytes() / 1048576).round();
    final allInstalled = _installedCount == aiPackModelIds.length;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, color: scheme.primary),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'AI pack · AI အစုံ တစ်ချက်နှိပ် install',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Auto Caption (မြန်မာ) + AI Remove + AI Voice (Shoon) — '
              '$totalMb MB တစ်ခါ download၊ ပြီးရင် offline အမြဲသုံး။ '
              '($_installedCount/${aiPackModelIds.length} installed)',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (_installing && _progress != null) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _progress!.fraction),
              const SizedBox(height: 6),
              Text(
                '${_progress!.index + 1}/${_progress!.total} '
                '${_nameOf(_progress!.modelId)} · '
                '${(_progress!.fraction * 100).round()}%',
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _checking || _installing || allInstalled
                  ? null
                  : _install,
              icon: Icon(
                allInstalled ? Icons.check_circle : Icons.download_outlined,
              ),
              label: Text(
                allInstalled
                    ? 'AI pack installed · အဆင်သင့်'
                    : _installing
                    ? 'Installing… download လုပ်နေသည်'
                    : 'Install AI pack ($totalMb MB)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key, this.modelManager, this.reportRunner});

  final LocalModelManager? modelManager;

  /// Injectable for tests.
  final Future<DiagnosticsReport> Function()? reportRunner;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  late final LocalModelManager _models =
      widget.modelManager ?? createDefaultModelManager();
  DiagnosticsReport? _report;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _running = true);
    final report =
        await (widget.reportRunner?.call() ?? runDiagnostics(models: _models));
    if (!mounted) return;
    setState(() {
      _report = report;
      _running = false;
    });
  }

  Future<void> _copy() async {
    final report = _report;
    if (report == null) return;
    await Clipboard.setData(ClipboardData(text: report.toText()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Report copied — paste it in your bug report. '
          'ကူးပြီးပါပြီ။',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final report = _report;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Diagnostics · စစ်ဆေးရန်'),
        actions: [
          IconButton(
            tooltip: 'Run again',
            onPressed: _running ? null : _run,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          AiPackCard(modelManager: _models),
          const SizedBox(height: 16),
          if (_running)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (report != null) ...[
            Text(
              'OK ${report.okCount} · FAIL ${report.failCount} · '
              'total ${report.checks.length}',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'FAIL ရှိရင် Copy report နှိပ်ပြီး ပို့ပေးပါ။',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            for (final check in report.checks)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    check.ok == null
                        ? Icons.help_outline
                        : check.ok!
                        ? Icons.check_circle
                        : Icons.cancel,
                    color: check.ok == null
                        ? scheme.onSurfaceVariant
                        : check.ok!
                        ? Colors.green
                        : scheme.error,
                  ),
                  title: Text(
                    check.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(check.detail),
                ),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _copy,
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy report · report ကူးရန်'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
