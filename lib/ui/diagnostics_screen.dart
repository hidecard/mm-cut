/// Diagnostics screen + one-tap AI pack card.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/diagnostics.dart';
import '../core/diagnostics_factory.dart';
import '../core/model_manager.dart';
import '../core/model_manager_factory.dart';
import 'design_system.dart';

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
  bool _checkingUpdates = false;
  List<String>? _staleModels;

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
        showMmSnack(
          context,
          'AI pack installed — ready offline. AI အကုန် သုံးလို့ရပြီ။',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyModelInstallError(e));
    } finally {
      if (mounted) setState(() => _installing = false);
      await _refresh();
    }
  }

  Future<void> _checkModelUpdates() async {
    setState(() {
      _checkingUpdates = true;
      _error = null;
    });
    try {
      final stale = await _models.modelsNeedingUpdate();
      if (mounted) setState(() => _staleModels = stale);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyModelInstallError(e));
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  Future<void> _updateStaleModels() async {
    final stale = _staleModels ?? const <String>[];
    setState(() {
      _installing = true;
      _error = null;
    });
    try {
      for (final id in stale) {
        await _models.updateModel(id);
      }
      if (mounted) {
        setState(() => _staleModels = const []);
        showMmSnack(context, 'Models updated · model အသစ် ရပြီ');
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
        padding: const EdgeInsets.all(MmSpace.lg),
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
              const SizedBox(height: MmSpace.md),
              MmProgressRow(
                label:
                    '${_progress!.index + 1}/${_progress!.total} '
                    '${_nameOf(_progress!.modelId)}',
                fraction: _progress!.fraction,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: MmSpace.md),
              MmStatusBanner(message: _error!, kind: MmStatusKind.error),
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
            if (_staleModels != null) ...[
              const SizedBox(height: MmSpace.md),
              MmStatusBanner(
                message: _staleModels!.isEmpty
                    ? 'Models up to date · model အကုန် အသစ်ဆုံး'
                    : 'Model update available: '
                          '${_staleModels!.map(_nameOf).join(', ')}',
                kind: _staleModels!.isEmpty
                    ? MmStatusKind.success
                    : MmStatusKind.info,
              ),
            ],
            const SizedBox(height: MmSpace.sm),
            OutlinedButton.icon(
              onPressed: _checking || _installing || _checkingUpdates
                  ? null
                  : (_staleModels != null && _staleModels!.isNotEmpty
                        ? _updateStaleModels
                        : _checkModelUpdates),
              icon: const Icon(Icons.update_outlined),
              label: Text(
                _checkingUpdates
                    ? 'Checking models… စစ်နေသည်'
                    : (_staleModels != null && _staleModels!.isNotEmpty
                          ? 'Update models · model အသစ် download'
                          : 'Check model updates · model update စစ်'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: OutlinedButton.styleFrom(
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
    showMmSnack(
      context,
      'Report copied — paste it in your bug report. ကူးပြီးပါပြီ။',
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              MmSpace.gutter(MediaQuery.sizeOf(context).width),
              MmSpace.lg,
              MmSpace.gutter(MediaQuery.sizeOf(context).width),
              MmSpace.xxl,
            ),
            children: [
              AiPackCard(modelManager: _models),
              const SizedBox(height: 16),
              if (_running)
                const Padding(
                  padding: EdgeInsets.all(MmSpace.xxl),
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: MmSpace.md),
                      Text('Checking sidecars… စစ်နေသည်'),
                    ],
                  ),
                )
              else if (report != null) ...[
                MmSectionHeader(
                  icon: Icons.health_and_safety_outlined,
                  title:
                      'OK ${report.okCount} · FAIL ${report.failCount} · '
                      'total ${report.checks.length}',
                  subtitle: 'FAIL ရှိရင် Copy report နှိပ်ပြီး ပို့ပေးပါ။',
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
                            ? scheme.primary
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
        ),
      ),
    );
  }
}
