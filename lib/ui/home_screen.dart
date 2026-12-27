/// CapCut-style home screen: New project button, one-tap
/// templates, and the projects list (thumbnail, name, clips /
/// duration / aspect, open / rename / delete). Projects autosave
/// from the editor into the library.
library;

import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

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
import '../core/update_check.dart';
import 'design_system.dart';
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
  'food-review': Icons.restaurant_outlined,
  'travel-diary': Icons.flight_outlined,
  'birthday': Icons.cake_outlined,
  'product-sale': Icons.shopping_bag_outlined,
  'noir-story': Icons.contrast_outlined,
  'vintage-memory': Icons.history_outlined,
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
    this.updateChecker,
    this.updateLauncher,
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

  /// App update check; null disables (tests). Fail-silent.
  final UpdateChecker? updateChecker;

  /// One-tap update opener; injectable for tests. Default opens
  /// the download URL in the system browser (Android then offers
  /// install; no REQUEST_INSTALL_PACKAGES — we never install
  /// silently). Returns false -> copy-link fallback.
  final Future<bool> Function(String url)? updateLauncher;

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
  UpdateInfo? _update;
  bool _updateDismissed = false;
  bool? _updateCheckEnabled;
  String _query = '';
  String _templateQuery = '';
  String _sort = 'newest'; // newest | name | duration

  List<ProjectEntry> get _visibleProjects {
    final q = _query.trim().toLowerCase();
    final list = [
      for (final e in _projects)
        if (q.isEmpty || e.name.toLowerCase().contains(q)) e,
    ];
    switch (_sort) {
      case 'name':
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      case 'duration':
        list.sort((a, b) => b.durationSeconds.compareTo(a.durationSeconds));
      default:
        list.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    }
    return list;
  }

  @override
  void initState() {
    super.initState();
    _reload();
    final checker = widget.updateChecker;
    if (checker != null) {
      checker.settings.isEnabled().then((v) {
        if (mounted) setState(() => _updateCheckEnabled = v);
      });
      checker.check().then((info) {
        if (mounted && info != null) setState(() => _update = info);
      });
    }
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

  void _snack(String message) => showMmSnack(context, message);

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
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Mm Cut',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (!MmBreakpoints.isCompact(width))
                    Text(
                      'Free · No watermark',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.2,
                        color: scheme.onSurfaceVariant,
                      ),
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
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: MmSpace.md),
                  Text('Loading projects… ပရောဂျက်များ ဖွင့်နေသည်'),
                ],
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(
                MmSpace.gutter(width),
                MmSpace.lg,
                MmSpace.gutter(width),
                MmSpace.xxl,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_update != null && !_updateDismissed) ...[
                          _updateBanner(_update!),
                          const SizedBox(height: MmSpace.md),
                        ],
                        _heroCard(width),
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
                        const SizedBox(height: MmSpace.xl),
                        const MmSectionHeader(
                          icon: Icons.dashboard_customize_outlined,
                          title: 'Templates · ပုံစံများ',
                          subtitle:
                              'One tap sets aspect, captions, look + '
                              'bundled music. Everything stays editable.',
                        ),
                        const SizedBox(height: MmSpace.md),
                        TextField(
                          key: const Key('template-search'),
                          decoration: const InputDecoration(
                            hintText: 'Search templates · ပုံစံ ရှာရန်',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (v) => setState(() => _templateQuery = v),
                        ),
                        const SizedBox(height: MmSpace.md),
                        Builder(
                          builder: (context) {
                            final q = _templateQuery.trim().toLowerCase();
                            final shown = [
                              for (final t in projectTemplates)
                                if (q.isEmpty ||
                                    t.label.toLowerCase().contains(q) ||
                                    t.burmeseLabel.contains(
                                      _templateQuery.trim(),
                                    ) ||
                                    t.description.toLowerCase().contains(q))
                                  t,
                            ];
                            if (shown.isEmpty) {
                              return const Text(
                                'No template matches · မတွေ့ပါ',
                              );
                            }
                            return SizedBox(
                              height:
                                  136 +
                                  MediaQuery.textScalerOf(context).scale(36),
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: shown.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: MmSpace.md),
                                itemBuilder: (context, i) => SizedBox(
                                  width: MmBreakpoints.isCompact(width)
                                      ? 148
                                      : 172,
                                  child: _templateCard(shown[i]),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: MmSpace.xl),
                        MmSectionHeader(
                          icon: Icons.video_library_outlined,
                          title: 'Projects · ပရောဂျက်များ',
                          subtitle: _projects.isEmpty
                              ? null
                              : '${_visibleProjects.length} of '
                                    '${_projects.length} · autosaved',
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Sort projects · စီရန်',
                            initialValue: _sort,
                            onSelected: (v) => setState(() => _sort = v),
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'newest',
                                child: Text('Newest first'),
                              ),
                              PopupMenuItem(
                                value: 'name',
                                child: Text('Name A–Z'),
                              ),
                              PopupMenuItem(
                                value: 'duration',
                                child: Text('Longest first'),
                              ),
                            ],
                            child: const Padding(
                              padding: EdgeInsets.all(MmSpace.sm),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.sort, size: 20),
                                  SizedBox(width: MmSpace.xs),
                                  Text('Sort'),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (_projects.isNotEmpty) ...[
                          const SizedBox(height: MmSpace.md),
                          TextField(
                            key: const Key('project-search'),
                            onChanged: (v) => setState(() => _query = v),
                            textInputAction: TextInputAction.search,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: 'Search projects · ပရောဂျက် ရှာရန်',
                              isDense: true,
                            ),
                          ),
                        ],
                        const SizedBox(height: MmSpace.md),
                        if (_projects.isEmpty)
                          _emptyProjects()
                        else if (_visibleProjects.isEmpty)
                          const MmEmptyState(
                            icon: Icons.search_off_outlined,
                            title: 'No match · မတွေ့ပါ',
                            hint: 'Try a different search word.',
                          )
                        else if (width >= 760)
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: width >= 1024 ? 3 : 2,
                                  crossAxisSpacing: MmSpace.md,
                                  mainAxisSpacing: MmSpace.md,
                                  mainAxisExtent: MediaQuery.textScalerOf(
                                    context,
                                  ).scale(106),
                                ),
                            itemCount: _visibleProjects.length,
                            itemBuilder: (context, i) =>
                                _projectTile(_visibleProjects[i]),
                          )
                        else
                          for (final entry in _visibleProjects) ...[
                            _projectTile(entry),
                            const SizedBox(height: 10),
                          ],
                        const SizedBox(height: MmSpace.xl),
                        const MmSectionHeader(
                          icon: Icons.auto_awesome_outlined,
                          title: 'AI & updates · AI နှင့် update',
                          subtitle:
                              'One-time model download, then offline. '
                              'Updates are optional and fail-silent.',
                        ),
                        const SizedBox(height: MmSpace.md),
                        AiPackCard(modelManager: widget.modelManager),
                        if (widget.updateChecker != null &&
                            _updateCheckEnabled != null)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text(
                              'Check for updates · update စစ်ရန်',
                              style: TextStyle(fontSize: 13),
                            ),
                            subtitle: const Text(
                              'Mm Cut $appVersion · GitHub latest release',
                              style: TextStyle(fontSize: 11),
                            ),
                            value: _updateCheckEnabled!,
                            onChanged: (v) async {
                              setState(() => _updateCheckEnabled = v);
                              await widget.updateChecker!.settings.setEnabled(
                                v,
                              );
                              if (!v && mounted) {
                                setState(() => _update = null);
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// CapCut-style hero: one big New project CTA. On wide windows
  /// the copy and button sit side by side; on phones stacked so
  /// the button stays full-width and thumb-sized (>=56).
  Widget _heroCard(double width) {
    final scheme = Theme.of(context).colorScheme;
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Create a video · ဖန်တီးရန်',
          style: Theme.of(context).textTheme.titleLarge,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: MmSpace.xs),
        Text(
          'Trim, captions, AI voice — free, on-device, no watermark.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
    final button = FilledButton.icon(
      onPressed: _creating ? null : () => _newProject(),
      icon: _creating
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : const Icon(Icons.add, size: 24),
      label: Text(
        width < MmBreakpoints.compact
            ? 'New project · အသစ်'
            : 'New project · ပရောဂျက် အသစ်',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(60),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MmRadius.lg),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(MmSpace.lg),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [scheme.primaryContainer, scheme.secondaryContainer],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(MmRadius.xl),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: width >= MmBreakpoints.medium
          ? Row(
              children: [
                Expanded(child: copy),
                const SizedBox(width: MmSpace.lg),
                SizedBox(width: 300, child: button),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                copy,
                const SizedBox(height: MmSpace.md),
                button,
              ],
            ),
    );
  }

  Widget _updateBanner(UpdateInfo info) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(MmSpace.md),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: MmRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.system_update_outlined,
                color: scheme.onPrimaryContainer,
              ),
              const SizedBox(width: MmSpace.sm),
              Expanded(
                child: Text(
                  'Update ${info.tag} available · အသစ် ရပြီ'
                  '${info.assetName == null ? '' : '\n${info.assetName}'}',
                  style: TextStyle(color: scheme.onPrimaryContainer),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.sm),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                key: const Key('update-download'),
                onPressed: () async {
                  var opened = false;
                  try {
                    opened =
                        await (widget.updateLauncher?.call(info.downloadUrl) ??
                            launchUrl(
                              Uri.parse(info.downloadUrl),
                              mode: LaunchMode.externalApplication,
                            ));
                  } catch (_) {
                    opened = false;
                  }
                  if (!opened) {
                    await Clipboard.setData(
                      ClipboardData(text: info.downloadUrl),
                    );
                    if (mounted) {
                      _snack(
                        'Could not open browser — download link copied · '
                        'link ကူးပြီးပြီ',
                      );
                    }
                  }
                },
                child: const Text('Download'),
              ),
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: info.downloadUrl),
                  );
                  if (mounted) {
                    _snack('Download link copied · link ကူးပြီးပြီ');
                  }
                },
                child: const Text('Copy link'),
              ),
              IconButton(
                tooltip: 'Dismiss',
                onPressed: () => setState(() => _updateDismissed = true),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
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
        customBorder: RoundedRectangleBorder(borderRadius: MmRadius.card),
        child: Padding(
          padding: const EdgeInsets.all(MmSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 38,
                width: double.infinity,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      scheme.primaryContainer,
                      scheme.secondaryContainer,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(MmRadius.md),
                ),
                child: Icon(
                  _templateIcons[template.id] ?? Icons.dashboard_customize,
                  color: scheme.primary,
                  size: 28,
                ),
              ),
              const SizedBox(height: MmSpace.sm),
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
    return MmEmptyState(
      icon: Icons.video_library_outlined,
      title: 'No projects yet · ပရောဂျက် မရှိသေးပါ',
      hint: 'Tap New project, or pick a template above.',
      action: FilledButton.icon(
        onPressed: _creating ? null : () => _newProject(),
        icon: const Icon(Icons.add),
        label: const Text('New project · အသစ်ဖွင့်ရန်'),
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
        customBorder: RoundedRectangleBorder(borderRadius: MmRadius.card),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Stack(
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
                  if (entry.durationSeconds > 0)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _fmtDuration(entry.durationSeconds),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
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
                      maxLines: 1,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
