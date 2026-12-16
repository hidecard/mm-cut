/// CapCut-style home screen: New project button, one-tap
/// templates, and the projects list (thumbnail, name, clips /
/// duration / aspect, open / rename / delete). Projects autosave
/// from the editor into the library.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/bridge_core_service.dart';
import '../core/image_bytes.dart';
import '../core/models.dart' hide Clip;
import '../core/music_cache.dart';
import '../core/music_library.dart';
import '../core/project_file.dart';
import '../core/project_library.dart';
import '../core/model_manager.dart';
import '../core/onboarding.dart';
import '../core/project_templates.dart';
import '../core/sidecar.dart';
import '../core/sidecar_factory.dart';
import 'diagnostics_screen.dart';
import 'editor_screen.dart';
import 'help_sheet.dart';

const _templateIcons = <String, IconData>{
  'tiktok-captions': Icons.music_video_outlined,
  'youtube-vlog': Icons.smart_display_outlined,
  'square-promo': Icons.campaign_outlined,
  'karaoke': Icons.mic_external_on_outlined,
  'cinematic': Icons.movie_outlined,
  'photo-slideshow': Icons.photo_library_outlined,
};

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.library,
    this.gateway,
    this.isDark = true,
    this.onToggleTheme,
    this.thumbnailProvider,
    this.musicLoopWriter,
    this.onboardingStore,
    this.modelManager,
  });

  final ProjectLibraryStore library;
  final BridgeCoreService? gateway;
  final bool isDark;
  final VoidCallback? onToggleTheme;

  /// Injectable for tests; defaults to FFmpeg thumbnails.
  final ClipThumbnailProvider? thumbnailProvider;

  /// Injectable for tests; defaults to generating the loop WAV.
  final MusicLoopWriter? musicLoopWriter;

  /// First-launch help flag; null disables auto-show (tests).
  final OnboardingStore? onboardingStore;

  /// Injectable for tests; AI pack card creates its own otherwise.
  final LocalModelManager? modelManager;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ProjectEntry> _projects = [];
  bool _loading = true;
  bool _creating = false;
  late final ClipThumbnailProvider _thumbs =
      widget.thumbnailProvider ?? createDefaultThumbnailProvider();
  final Map<String, Future<Uint8List?>> _thumbCache = {};

  @override
  void initState() {
    super.initState();
    _reload();
    final store = widget.onboardingStore;
    if (store != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || await store.hasSeenHelp()) return;
        if (!mounted) return;
        await showHelpSheet(context);
        await store.markHelpSeen();
      });
    }
  }

  Future<void> _reload() async {
    final projects = await widget.library.listProjects();
    if (!mounted) return;
    setState(() {
      _projects = projects;
      _loading = false;
    });
  }

  String _fmtDuration(double seconds) {
    if (!seconds.isFinite || seconds <= 0) return '0:00';
    final m = seconds ~/ 60;
    final s = (seconds % 60).floor();
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _fmtUpdated(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _openEditor(ProjectEntry entry) async {
    MmCutProject project;
    try {
      project = entry.project;
    } catch (_) {
      _snack('Project file is damaged and cannot open. · ဖိုင် ပျက်နေသည်');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EditorScreen(
          gateway: widget.gateway,
          initialProject: project,
          projectName: entry.name,
          isDark: widget.isDark,
          onToggleTheme: widget.onToggleTheme,
          onAutosaveProject: (json) async {
            entry
              ..projectJson = json
              ..updatedAtMs = DateTime.now().millisecondsSinceEpoch;
            await widget.library.saveProject(entry);
          },
        ),
      ),
    );
    _thumbCache.clear();
    await _reload();
  }

  Future<void> _newProject({ProjectTemplate? template}) async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      var project = blankProject();
      var name = 'Untitled project';
      if (template != null) {
        name = template.label;
        AudioTrack? track;
        final loop = template.musicLoop;
        if (loop != null) {
          final writer = widget.musicLoopWriter ?? writeBundledLoop;
          final path = await writer(loop);
          if (path != null) {
            track = AudioTrack(
              id: 'track-template-${template.id}',
              name: '${loop.name} (bundled loop)',
              sourcePath: path,
              kind: AudioTrackKind.music,
              volume: 0.5,
              loop: true,
              sourceDuration: loop.durationSeconds,
            );
          }
        }
        project = template.apply(project, musicTrack: track);
        if (track == null && mounted) {
          _snack(
            'Template applied. Bundled music needs the native app '
            '(web cannot write the loop file).',
          );
        }
      }
      final now = DateTime.now();
      final entry = ProjectEntry(
        id: newProjectId(now),
        name: '$name · ${_fmtUpdated(now.millisecondsSinceEpoch)}',
        updatedAtMs: now.millisecondsSinceEpoch,
        projectJson: project.encode(),
      );
      await widget.library.saveProject(entry);
      if (!mounted) return;
      await _openEditor(entry);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _rename(ProjectEntry entry) async {
    final controller = TextEditingController(text: entry.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename project · နာမည်ပြောင်းရန်'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Project name'),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // Dispose after the dialog close animation finishes; disposing
    // immediately breaks the still-animating TextField.
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    if (name == null || name.trim().isEmpty || !mounted) return;
    entry
      ..name = name.trim()
      ..updatedAtMs = DateTime.now().millisecondsSinceEpoch;
    await widget.library.saveProject(entry);
    await _reload();
  }

  Future<void> _delete(ProjectEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete project? · ဖျက်မလား'),
        content: Text(
          '"${entry.name}" will be removed from Mm Cut. '
          'Your original video files are not touched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.library.deleteProject(entry.id);
    _thumbCache.remove(entry.id);
    await _reload();
    if (mounted) _snack('Project deleted. · ဖျက်ပြီးပါပြီ');
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        showCloseIcon: true,
      ),
    );
  }

  Future<Uint8List?> _thumbnailFor(ProjectEntry entry) {
    return _thumbCache.putIfAbsent(entry.id, () async {
      final clip = entry.firstClip;
      if (clip == null || clip.isDemo) return null;
      try {
        return clip.isImage
            ? await readImageBytes(clip.sourcePath)
            : await _thumbs.thumbnailFor(clip);
      } catch (_) {
        return null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                Icons.movie_filter_outlined,
                color: scheme.onPrimary,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Mm Cut',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  Text(
                    'Free · On-device · No watermark',
                    style: TextStyle(fontSize: 11, height: 1.2),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Help · သုံးနည်း',
            onPressed: () => showHelpSheet(context),
            icon: const Icon(Icons.help_outline),
          ),
          IconButton(
            tooltip: 'Diagnostics · စစ်ဆေးရန်',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    DiagnosticsScreen(modelManager: widget.modelManager),
              ),
            ),
            icon: const Icon(Icons.health_and_safety_outlined),
          ),
          IconButton(
            tooltip: widget.isDark
                ? 'Switch to light theme'
                : 'Switch to dark theme',
            onPressed: widget.onToggleTheme,
            icon: Icon(
              widget.isDark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: _creating ? null : () => _newProject(),
                          icon: const Icon(Icons.add, size: 22),
                          label: const Text(
                            'New project · ပရောဂျက် အသစ်',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        if (!widget.library.isAvailable) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Web: projects last for this session only. '
                            'Use the Android/desktop app to keep them.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: 16),
                        AiPackCard(modelManager: widget.modelManager),
                        const SizedBox(height: 24),
                        Text(
                          'Templates · ပုံစံများ (one tap)',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Aspect, captions, look + bundled music set '
                          'for you. Everything stays editable.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: width >= 900
                                    ? 3
                                    : (width >= 560 ? 3 : 2),
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                mainAxisExtent: 132,
                              ),
                          itemCount: projectTemplates.length,
                          itemBuilder: (context, i) =>
                              _templateCard(projectTemplates[i]),
                        ),
                        const SizedBox(height: 28),
                        Text(
                          'Projects · ပရောဂျက်များ',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 12),
                        if (_projects.isEmpty)
                          _emptyProjects()
                        else
                          for (final entry in _projects) ...[
                            _projectTile(entry),
                            const SizedBox(height: 10),
                          ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _templateCard(ProjectTemplate template) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _creating ? null : () => _newProject(template: template),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                _templateIcons[template.id] ?? Icons.dashboard_customize,
                color: scheme.primary,
                size: 26,
              ),
              const SizedBox(height: 8),
              Text(
                template.label,
                style: const TextStyle(fontWeight: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                template.burmeseLabel,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const Spacer(),
              Text(
                template.resolutionLabel,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyProjects() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(Icons.video_library_outlined, size: 40, color: scheme.primary),
          const SizedBox(height: 10),
          const Text(
            'No projects yet · ပရောဂျက် မရှိသေးပါ',
            style: TextStyle(fontWeight: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'Tap New project, or pick a template above.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _projectTile(ProjectEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openEditor(entry),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: FutureBuilder<Uint8List?>(
                    future: _thumbnailFor(entry),
                    builder: (context, snapshot) {
                      final bytes = snapshot.data;
                      if (bytes != null && bytes.isNotEmpty) {
                        return Image.memory(bytes, fit: BoxFit.cover);
                      }
                      return Container(
                        color: scheme.primaryContainer,
                        child: Icon(
                          entry.clipCount == 0
                              ? Icons.movie_outlined
                              : Icons.play_circle_outline,
                          color: scheme.onPrimaryContainer,
                          size: 30,
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${entry.clipCount} clips · '
                      '${_fmtDuration(entry.durationSeconds)} · '
                      '${entry.aspect.label}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (_fmtUpdated(entry.updatedAtMs).isNotEmpty)
                      Text(
                        _fmtUpdated(entry.updatedAtMs),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Project actions',
                onSelected: (value) {
                  if (value == 'open') _openEditor(entry);
                  if (value == 'rename') _rename(entry);
                  if (value == 'delete') _delete(entry);
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'open',
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Open'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'rename',
                    child: ListTile(
                      leading: Icon(Icons.drive_file_rename_outline),
                      title: Text('Rename'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading: Icon(Icons.delete_outline),
                      title: Text('Delete'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
