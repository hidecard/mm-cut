import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ai_jobs.dart';
import '../core/ai_voice.dart';
import '../core/auto_caption.dart';
import '../core/background_remove.dart';
import '../core/bridge_core_service.dart';
import '../core/core_service.dart';
import '../core/export_executor.dart';
import '../core/export_executor_factory.dart';
import '../core/file_picker_media_picker.dart';
import '../core/image_bytes.dart';
import '../core/media_import.dart';
import '../core/media_probe_factory.dart';
import '../core/model_manager.dart';
import '../core/model_manager_factory.dart';
import '../core/models.dart';
import '../core/project_file.dart';
import '../core/project_store.dart';
import '../core/project_store_factory.dart';
import '../core/temp_text_file.dart';
import '../core/sidecar.dart';
import '../core/sidecar_factory.dart';
import 'preview_frame.dart';

enum EditorTool { edit, captions, autoCaption, aiRemove, aiVoice, export }

/// Test seam only: when a fake runner is injected into [EditorScreen],
/// FFmpeg stages are treated as already-done so widget tests can drive
/// the runner. Production always uses the located-FFmpeg job factories.
Future<ProcessHandle> _injectedRunnerStarter(
  String executable,
  List<String> args,
) async => _DoneHandle();

class _DoneHandle implements ProcessHandle {
  @override
  Stream<String> get stdoutLines => const Stream.empty();
  @override
  Stream<String> get stderrLines => const Stream.empty();
  @override
  Future<int> get exitCode async => 0;
  @override
  bool kill() => false;
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    this.core = const LocalCoreService(),
    this.gateway,
    this.mediaPicker,
    this.mediaProbe,
    this.exportExecutor,
    this.modelManager,
    this.whisperRunner,
    this.mattingRunner,
    this.captionJob,
    this.backgroundRemoveJob,
    this.ttsRunner,
    this.thumbnailProvider,
    this.projectStore,
  });

  /// Synchronous core for hot paths (playhead, trim sliders).
  final CoreService core;

  /// Async gateway: Rust bridge when linked, Dart fallback otherwise.
  /// Defaults to Dart fallback (tests / web / missing native library).
  final BridgeCoreService? gateway;

  /// Injectable for tests; defaults to the real file_picker picker.
  final MediaPicker? mediaPicker;

  /// Injectable for tests; defaults to the platform metadata probe.
  final MediaProbe? mediaProbe;

  /// Injectable for tests; defaults to the platform FFmpeg executor
  /// (real process on native, honest unavailable on web).
  final ExportExecutor? exportExecutor;

  /// Injectable for tests; defaults to the platform model manager
  /// (real HTTPS download + disk cache on native, honest web stub).
  final LocalModelManager? modelManager;

  /// Injectable for tests; defaults to the located whisper-cli
  /// sidecar runner, or honest unavailable with the env var to set.
  final WhisperRunner? whisperRunner;

  /// Injectable for tests; defaults to the located ONNX matting
  /// sidecar runner, or honest unavailable with the env var to set.
  final MattingRunner? mattingRunner;

  /// Injectable for tests; defaults to the located FFmpeg + whisper
  /// auto-caption job (extraction + transcription end-to-end).
  final AutoCaptionJob? captionJob;

  /// Injectable for tests; defaults to the located FFmpeg + ONNX
  /// matting background-removal job (extract + matte + composite).
  final BackgroundRemoveJob? backgroundRemoveJob;

  /// Injectable for tests; defaults to the located ONNX TTS sidecar
  /// runner, or honest unavailable with the env var to set.
  final TtsRunner? ttsRunner;

  /// Injectable for tests; defaults to FFmpeg thumbnails/waveforms
  /// when FFmpeg is located, honest placeholder otherwise.
  final ClipThumbnailProvider? thumbnailProvider;

  /// Injectable for tests; defaults to file_picker project open/save.
  final ProjectStore? projectStore;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final List<Clip> _clips = [
    Clip(
      id: 'demo-1',
      name: 'Demo clip 1 — Intro',
      sourcePath: 'demo://intro',
      sourceDuration: 12,
    ),
    Clip(
      id: 'demo-2',
      name: 'Demo clip 2 — Main',
      sourcePath: 'demo://main',
      sourceDuration: 20,
    ),
    Clip(
      id: 'demo-3',
      name: 'Demo clip 3 — Outro',
      sourcePath: 'demo://outro',
      sourceDuration: 8,
    ),
  ];
  final List<CaptionCue> _cues = [
    CaptionCue(
      id: 'cue-1',
      start: 0,
      end: 3,
      text: 'Mm Cut — free video editor',
    ),
    CaptionCue(
      id: 'cue-2',
      start: 3,
      end: 6.5,
      text: 'Auto caption, AI remove, AI voice — no API',
    ),
  ];

  int _selected = 0;
  double _playhead = 0;
  bool _playing = false;
  Timer? _timer;
  AspectPreset _aspect = AspectPreset.vertical;
  EditorTool _tool = EditorTool.edit;
  int _exportHeight = 1920;
  FitMode _fitMode = FitMode.pad;
  bool _burnCaptions = false;
  BackgroundTrack? _backgroundTrack;
  final ProjectHistory _history = ProjectHistory();
  int _demoCounter = 3;
  int _cueCounter = 2;
  int _importCounter = 0;
  bool _importing = false;
  String _coreVersionLabel = 'checking…';
  late String _srtPreview;
  late String _exportPlanText;

  late final BridgeCoreService _gateway =
      widget.gateway ?? BridgeCoreService.fallbackOnly(fallback: widget.core);
  late final MediaPicker _mediaPicker =
      widget.mediaPicker ?? const FilePickerMediaPicker();
  late final MediaProbe _mediaProbe =
      widget.mediaProbe ?? createDefaultMediaProbe();
  late final ExportExecutor _exportExecutor =
      widget.exportExecutor ?? createDefaultExportExecutor();
  late final ProjectStore _projectStore =
      widget.projectStore ?? createDefaultProjectStore();
  bool _exporting = false;
  double? _exportFraction;
  String? _exportStatus;

  @override
  void initState() {
    super.initState();
    // Instant local values first; the gateway (Rust when linked)
    // refreshes them asynchronously without blocking first frame.
    _srtPreview = widget.core.captionsToSrt(_cues);
    _exportPlanText = widget.core
        .exportPlan(
          _clips,
          _settings,
          'mm-cut-export.mp4',
          burnInSrtPath: _burnCaptions ? 'mm-cut-captions.srt' : null,
        )
        .join(' ');
    _history.record(_snapshot());
    _refreshCoreVersion();
    _refreshSrt();
  }

  Future<void> _refreshCoreVersion() async {
    final version = await _gateway.coreVersion();
    if (!mounted) return;
    setState(() {
      _coreVersionLabel = _gateway.usingBridge
          ? 'Rust core v$version (native library linked)'
          : 'Dart fallback core (Rust library not linked in this build)';
    });
  }

  Future<void> _refreshSrt() async {
    final srt = await _gateway.captionsToSrt(_cues);
    if (!mounted) return;
    setState(() => _srtPreview = srt);
  }

  ExportSettings get _settings => settingsFor(
    _aspect,
    _exportHeight,
    fitMode: _fitMode,
    burnCaptions: _burnCaptions,
    backgroundTrack: _backgroundTrack,
  );

  Future<void> _refreshExportPlan() async {
    final plan = await _gateway.exportPlan(
      _clips,
      _settings,
      'mm-cut-export.mp4',
      burnInSrtPath: _burnCaptions ? 'mm-cut-captions.srt' : null,
    );
    if (!mounted) return;
    setState(() => _exportPlanText = plan.join(' '));
  }

  /// Real download/verify/cache state machine. Whisper base is pinned
  /// (verified URL + SHA-256), so its install button is live on native;
  /// unpinned entries stay honestly disabled (docs/ai-models.md).
  late final LocalModelManager _models =
      widget.modelManager ??
      createDefaultModelManager(
        onStateChanged: (_) {
          if (mounted) setState(() {});
        },
      );

  late final AutoCaptionJob _captionJob =
      widget.captionJob ??
      (widget.whisperRunner != null
          ? AutoCaptionJob(
              ffmpegPath: 'ffmpeg',
              starter: _injectedRunnerStarter,
              whisper: widget.whisperRunner!,
              wavPath: 'mm-cut-caption-audio.wav',
              fileSize: (_) async => 1,
            )
          : createDefaultAutoCaptionJob());
  CaptionLanguage _captionLanguage = CaptionLanguage.auto;
  bool _captioning = false;
  String? _captionStatus;

  late final BackgroundRemoveJob _bgJob =
      widget.backgroundRemoveJob ??
      (widget.mattingRunner != null
          ? BackgroundRemoveJob(
              ffmpegPath: 'ffmpeg',
              starter: _injectedRunnerStarter,
              matting: widget.mattingRunner!,
              workDir: 'mm-cut-bg-work',
              outputDir: 'mm-cut-output',
              fileSize: (_) async => 1,
            )
          : createDefaultBackgroundRemoveJob());
  BackgroundStyle _bgStyle = BackgroundStyle.blur;
  bool _removingBg = false;
  String? _bgStatus;

  late final ClipThumbnailProvider _thumbs =
      widget.thumbnailProvider ?? createDefaultThumbnailProvider();

  /// Preview image bytes per clip (photo file / video thumbnail),
  /// cached so playhead ticks do not re-read or re-extract.
  final Map<String, Future<Uint8List?>> _previewBytesCache = {};

  Future<Uint8List?> _previewBytesFor(Clip clip) {
    final key = '${clip.id}|${clip.sourcePath}|${clip.kind.name}';
    return _previewBytesCache.putIfAbsent(
      key,
      () => clip.isImage
          ? readImageBytes(clip.sourcePath)
          : _thumbs.thumbnailFor(clip),
    );
  }

  late final TtsRunner _tts = widget.ttsRunner ?? createDefaultTtsRunner();
  final TextEditingController _voiceText = TextEditingController();
  NaraVoice _voice = NaraVoice.shoon;
  bool _synthesizing = false;
  String? _voiceStatus;
  int _voiceCounter = 0;

  double get _total => widget.core.totalDuration(_clips);
  Clip? get _selectedClip =>
      _clips.isEmpty ? null : _clips[_selected.clamp(0, _clips.length - 1)];

  @override
  void dispose() {
    _voiceText.dispose();
    _timer?.cancel();
    _exportExecutor.cancel();
    super.dispose();
  }

  void _togglePlay() {
    if (_total <= 0) return;
    setState(() {
      // Pressing Play at the end restarts from the beginning.
      if (!_playing && _playhead >= _total) _playhead = 0;
      _playing = !_playing;
    });
    _timer?.cancel();
    if (_playing) {
      _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted) {
          _timer?.cancel();
          return;
        }
        setState(() {
          _playhead += 0.1;
          if (_playhead >= _total) {
            _playhead = _total;
            _playing = false;
            _timer?.cancel();
          }
        });
      });
    }
  }

  void _clampPlayhead() {
    _playhead = _playhead.clamp(0, _total).toDouble();
  }

  String _fmt(double seconds) {
    if (!seconds.isFinite || seconds < 0) seconds = 0;
    final m = seconds ~/ 60;
    final s = (seconds % 60).floor();
    final tenth = ((seconds % 1) * 10).floor();
    return '$m:${s.toString().padLeft(2, '0')}.$tenth';
  }

  // ---------- Project save/load + undo/redo ----------
  MmCutProject _snapshot() => MmCutProject(
    clips: _clips,
    cues: _cues,
    aspect: _aspect,
    exportHeight: _exportHeight,
    fitMode: _fitMode,
    burnCaptions: _burnCaptions,
    selectedIndex: _selected,
    backgroundTrack: _backgroundTrack,
  );

  void _recordHistory() => _history.record(_snapshot());

  void _applyProject(MmCutProject project) {
    setState(() {
      _clips
        ..clear()
        ..addAll(project.clips);
      _cues
        ..clear()
        ..addAll(project.cues);
      _aspect = project.aspect;
      _exportHeight = project.exportHeight;
      _fitMode = project.fitMode;
      _burnCaptions = project.burnCaptions;
      _backgroundTrack = project.backgroundTrack;
      _selected = project.selectedIndex.clamp(0, _clips.length - 1);
      _playhead = _playhead.clamp(0, _total);
    });
    _refreshSrt();
    _refreshExportPlan();
  }

  void _undo() {
    final project = _history.undo();
    if (project == null) return;
    _applyProject(project);
    _snack('Undone.');
  }

  void _redo() {
    final project = _history.redo();
    if (project == null) return;
    _applyProject(project);
    _snack('Redone.');
  }

  Future<void> _saveProject() async {
    try {
      final path = await _projectStore.saveProject(
        'project.mmcut.json',
        utf8.encode(_snapshot().encode()),
      );
      if (path != null) _snack('Project saved: $path');
    } catch (error) {
      _snack('Project save failed: $error');
    }
  }

  Future<void> _openProject() async {
    try {
      final picked = await _projectStore.pickProject();
      if (picked == null) return;
      final project = MmCutProject.decode(utf8.decode(picked.bytes));
      if (!mounted) return;
      _applyProject(project);
      _recordHistory();
      _snack(
        'Project opened: ${picked.name} '
        '(${project.clips.length} clips, ${project.cues.length} cues). '
        'Media is referenced by path, not embedded.',
      );
    } catch (error) {
      _snack('Project open failed: $error');
    }
  }

  Future<void> _split() async {
    final before = _clips.length;
    // Routed through the gateway: Rust core when linked, Dart fallback
    // otherwise. Identical logic either way.
    final result = await _gateway.splitAt(List.of(_clips), _playhead);
    if (!mounted) return;
    setState(() {
      _clips
        ..clear()
        ..addAll(result);
    });
    if (result.length != before) _recordHistory();
    _refreshExportPlan();
    if (result.length == before) {
      _snack('Move the playhead inside a clip to split it.');
    }
  }

  /// Real media import: pick a video, probe its real duration from
  /// container metadata, and only then add it to the timeline. Unknown
  /// duration blocks the import with a clear message — never guessed.
  Future<void> _importVideo() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final source = await _mediaPicker.pickVideo();
      if (source == null) return; // user cancelled
      final info = await _mediaProbe.probeInfo(source);
      final duration = info.durationSeconds;
      if (!mounted) return;
      if (duration == null || !duration.isFinite || duration <= 0) {
        _snack(
          'Could not read the duration of ${source.name}. '
          'MP4/MOV/WAV work built-in; MKV/WebM/MP3 need ffprobe '
          'installed. Clip not added.',
        );
        return;
      }
      _importCounter++;
      final clip = clipFromSource(
        source,
        duration,
        id: 'import-$_importCounter',
        hasAudio: info.hasAudio,
      );
      setState(() {
        _clips.add(clip);
        _selected = _clips.length - 1;
      });
      _recordHistory();
      _refreshExportPlan();
      _snack(
        'Imported ${clip.name} (${_fmt(duration)}s)'
        '${clip.hasAudio ? '' : ' — silent clip, export adds silence'}.',
      );
    } catch (error) {
      if (mounted) _snack('Import failed: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Photo import: still image clip, display duration editable in the
  /// edit panel (default 3s — a user choice, not a probed value).
  Future<void> _importPhoto() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final source = await _mediaPicker.pickPhoto();
      if (source == null || !mounted) return;
      _importCounter++;
      final clip = clipFromImage(source, id: 'import-$_importCounter');
      setState(() {
        _clips.add(clip);
        _selected = _clips.length - 1;
      });
      _recordHistory();
      _refreshExportPlan();
      _snack(
        'Imported photo ${clip.name} — shown for '
        '${_fmt(clip.duration)}s (adjust in Edit).',
      );
    } catch (error) {
      if (mounted) _snack('Photo import failed: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Music import: background track mixed under clip audio in export,
  /// looped to cover the timeline. Volume slider in the edit panel.
  Future<void> _importMusic() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final source = await _mediaPicker.pickAudio();
      if (source == null || !mounted) return;
      final info = await _mediaProbe.probeInfo(source);
      if (!mounted) return;
      final track = backgroundTrackFromSource(
        source,
        durationSeconds: info.durationSeconds,
      );
      setState(() => _backgroundTrack = track);
      _recordHistory();
      _refreshExportPlan();
      _snack(
        'Background music: ${track.name}'
        '${track.sourceDuration != null ? ' (${_fmt(track.sourceDuration!)}s, looped)' : ' (looped)'}'
        ' — volume in Edit.',
      );
    } catch (error) {
      if (mounted) _snack('Music import failed: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _deleteSelected() {
    if (_clips.length <= 1) {
      _snack('Keep at least one clip on the timeline.');
      return;
    }
    setState(() {
      _clips.removeAt(_selected);
      _selected = _selected.clamp(0, _clips.length - 1);
      _playhead = _playhead.clamp(0, _total);
    });
    _recordHistory();
    _refreshExportPlan();
  }

  void _moveSelected(int delta) {
    final target = _selected + delta;
    if (target < 0 || target >= _clips.length) return;
    setState(() {
      final clip = _clips.removeAt(_selected);
      _clips.insert(target, clip);
      _selected = target;
    });
    _recordHistory();
    _refreshExportPlan();
  }

  void _addDemoClip() {
    _demoCounter++;
    setState(() {
      _clips.add(
        Clip(
          id: 'demo-$_demoCounter',
          name: 'Demo clip $_demoCounter',
          sourcePath: 'demo://clip-$_demoCounter',
          sourceDuration: 10,
        ),
      );
      _selected = _clips.length - 1;
    });
    _recordHistory();
    _refreshExportPlan();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Landscape phones get the side-by-side layout too; a short portrait
    // window scrolls instead of overflowing.
    final isDesktop =
        size.width >= 900 || (size.width >= 640 && size.height < 560);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () {
          if (!_editingText) _undo();
        },
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): () {
          if (!_editingText) _redo();
        },
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () {
          if (!_editingText) _redo();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Mm Cut'),
            actions: [
              IconButton(
                tooltip: 'Undo (Ctrl+Z)',
                onPressed: _history.canUndo ? _undo : null,
                icon: const Icon(Icons.undo),
              ),
              IconButton(
                tooltip: 'Redo (Ctrl+Shift+Z)',
                onPressed: _history.canRedo ? _redo : null,
                icon: const Icon(Icons.redo),
              ),
              IconButton(
                tooltip: 'Open project (.mmcut.json)',
                onPressed: _openProject,
                icon: const Icon(Icons.folder_open_outlined),
              ),
              IconButton(
                tooltip: 'Save project (.mmcut.json)',
                onPressed: _saveProject,
                icon: const Icon(Icons.save_outlined),
              ),
              if (MediaQuery.sizeOf(context).width >= 600)
                const Chip(
                  avatar: Icon(Icons.lock_open, size: 16),
                  label: Text('Free · No API · On-device'),
                )
              else
                const Tooltip(
                  message: 'Free · No API · On-device',
                  child: Icon(Icons.lock_open),
                ),
              const SizedBox(width: 12),
            ],
          ),
          body: isDesktop
              ? _desktopLayout()
              : (size.height < 560 ? _scrollLayout() : _phoneLayout()),
        ),
      ),
    );
  }

  bool get _editingText {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    return focusContext != null &&
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  Widget _desktopLayout() {
    return Column(
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 3, child: _previewArea()),
              SizedBox(
                width: MediaQuery.sizeOf(context).width < 900 ? 320 : 380,
                child: _toolPanel(),
              ),
            ],
          ),
        ),
        _timeline(),
      ],
    );
  }

  Widget _scrollLayout() {
    return SingleChildScrollView(
      child: Column(
        children: [
          SizedBox(height: 300, child: _previewArea()),
          _timeline(),
          SizedBox(height: 320, child: _toolPanel()),
        ],
      ),
    );
  }

  Widget _phoneLayout() {
    return Column(
      children: [
        Expanded(child: _previewArea()),
        _timeline(),
        SizedBox(height: 260, child: _toolPanel()),
      ],
    );
  }

  // ---------- Preview ----------
  Widget _previewArea() {
    final clipIndex = widget.core.clipIndexAt(_clips, _playhead);
    final currentClip = clipIndex >= 0 ? _clips[clipIndex] : _selectedClip;
    var localTime = 0.0;
    if (clipIndex >= 0) {
      var start = 0.0;
      for (var i = 0; i < clipIndex; i++) {
        start += _clips[i].duration;
      }
      localTime = (_playhead - start).clamp(0.0, _clips[clipIndex].duration);
    }
    CaptionCue? currentCue;
    for (final cue in _cues) {
      if (cue.contains(_playhead)) currentCue = cue;
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final preset in AspectPreset.values)
                ChoiceChip(
                  label: Text(preset.label),
                  selected: _aspect == preset,
                  onSelected: (_) {
                    setState(() => _aspect = preset);
                    _recordHistory();
                    _refreshExportPlan();
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: _aspect.ratio,
                child: currentClip == null
                    ? const PreviewFrame(clip: null, localTime: 0)
                    : FutureBuilder<Uint8List?>(
                        future: _previewBytesFor(currentClip),
                        builder: (context, snapshot) => PreviewFrame(
                          clip: currentClip,
                          localTime: localTime,
                          cue: currentCue,
                          imageBytes: snapshot.data,
                          fitMode: _fitMode,
                        ),
                      ),
              ),
            ),
          ),
          if (MediaQuery.sizeOf(context).height >= 560) ...[
            const SizedBox(height: 4),
            Text(
              'Preview approximates export; speed/volume/reverse = badges.',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Back to start',
                onPressed: () => setState(() => _playhead = 0),
                icon: const Icon(Icons.skip_previous),
              ),
              FilledButton.icon(
                onPressed: _togglePlay,
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                label: Text(_playing ? 'Pause' : 'Play'),
              ),
              const SizedBox(width: 12),
              Text('${_fmt(_playhead)} / ${_fmt(_total)}'),
            ],
          ),
        ],
      ),
    );
  }

  // ---------- Timeline ----------
  Widget _timeline() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timeline, size: 18),
              const SizedBox(width: 6),
              Text('Timeline', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Import video',
                        onPressed: _importing ? null : _importVideo,
                        icon: const Icon(Icons.video_library_outlined),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Import photo',
                        onPressed: _importing ? null : _importPhoto,
                        icon: const Icon(Icons.photo_outlined),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Import music',
                        onPressed: _importing ? null : _importMusic,
                        icon: const Icon(Icons.music_note_outlined),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Add demo clip',
                        onPressed: _addDemoClip,
                        icon: const Icon(Icons.add_box_outlined),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Split at playhead',
                        onPressed: _split,
                        icon: const Icon(Icons.content_cut),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Move clip left',
                        onPressed: () => _moveSelected(-1),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Move clip right',
                        onPressed: () => _moveSelected(1),
                        icon: const Icon(Icons.arrow_forward),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Delete selected clip',
                        onPressed: _deleteSelected,
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Semantics(
            label: 'Playhead position',
            value: '${_fmt(_playhead)} of ${_fmt(_total)} seconds',
            child: Slider(
              key: const Key('playhead-slider'),
              value: _playhead.clamp(0, _total == 0 ? 1 : _total).toDouble(),
              max: _total == 0 ? 1 : _total,
              onChanged: (v) => setState(() => _playhead = v),
            ),
          ),
          // Clips keep a usable minimum width and the strip scrolls
          // horizontally instead of squeezing/overflowing with many clips.
          SizedBox(
            height: 64,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const pxPerSecond = 14.0;
                const minClipWidth = 76.0;
                final desired = [
                  for (final clip in _clips)
                    (clip.duration * pxPerSecond).clamp(
                      minClipWidth,
                      double.infinity,
                    ),
                ];
                final desiredTotal = desired.fold(0.0, (a, b) => a + b);
                final scale =
                    desiredTotal > 0 && desiredTotal < constraints.maxWidth
                    ? constraints.maxWidth / desiredTotal
                    : 1.0;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < _clips.length; i++)
                        SizedBox(
                          width: desired[i] * scale,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Semantics(
                              button: true,
                              selected: i == _selected,
                              label:
                                  'Clip ${i + 1}: ${_clips[i].name}, '
                                  '${_fmt(_clips[i].duration)} seconds',
                              child: InkWell(
                                onTap: () => setState(() => _selected = i),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  height: 64,
                                  decoration: BoxDecoration(
                                    color: i == _selected
                                        ? scheme.primary
                                        : scheme.secondaryContainer,
                                    borderRadius: BorderRadius.circular(10),
                                    border: i == _selected
                                        ? Border.all(
                                            color: scheme.onPrimary,
                                            width: 2,
                                          )
                                        : null,
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        // Real FFmpeg frame when available;
                                        // honest placeholder icon otherwise
                                        // (demo clip / no FFmpeg / failure).
                                        FutureBuilder(
                                          future: _thumbs.thumbnailFor(
                                            _clips[i],
                                          ),
                                          builder: (context, snapshot) {
                                            final bytes = snapshot.data;
                                            if (bytes == null) {
                                              return Icon(
                                                _clips[i].isDemo
                                                    ? Icons.movie_outlined
                                                    : Icons
                                                          .image_not_supported_outlined,
                                                color: i == _selected
                                                    ? scheme.onPrimary
                                                    : scheme
                                                          .onSecondaryContainer,
                                              );
                                            }
                                            return Image.memory(
                                              bytes,
                                              fit: BoxFit.cover,
                                              gaplessPlayback: true,
                                            );
                                          },
                                        ),
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            color: Colors.black54,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            child: Text(
                                              '${_clips[i].name} · '
                                              '${_fmt(_clips[i].duration)}s',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (_selectedClip != null && !_selectedClip!.isDemo)
            FutureBuilder(
              future: _thumbs.waveformFor(_selectedClip!),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _thumbs.isAvailable
                          ? 'Waveform unavailable for this clip.'
                          : 'Waveform needs FFmpeg (see Export panel).',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Image.memory(
                    bytes,
                    height: 36,
                    width: double.infinity,
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // ---------- Tool panel ----------
  Widget _toolPanel() {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              _toolChip(EditorTool.edit, Icons.tune, 'Edit'),
              _toolChip(
                EditorTool.captions,
                Icons.subtitles_outlined,
                'Captions',
              ),
              _toolChip(
                EditorTool.autoCaption,
                Icons.record_voice_over_outlined,
                'Auto Caption',
              ),
              _toolChip(
                EditorTool.aiRemove,
                Icons.auto_fix_high_outlined,
                'AI Remove',
              ),
              _toolChip(EditorTool.aiVoice, Icons.mic_outlined, 'AI Voice'),
              _toolChip(EditorTool.export, Icons.ios_share, 'Export'),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: switch (_tool) {
              EditorTool.edit => _editPanel(),
              EditorTool.captions => _captionsPanel(),
              EditorTool.autoCaption => _aiPanel(AiJobKind.autoCaption),
              EditorTool.aiRemove => _aiPanel(AiJobKind.backgroundRemove),
              EditorTool.aiVoice => _aiPanel(AiJobKind.aiVoice),
              EditorTool.export => _exportPanel(),
            },
          ),
        ),
      ],
    );
  }

  Widget _toolChip(EditorTool tool, IconData icon, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        avatar: Icon(icon, size: 16),
        label: Text(label),
        selected: _tool == tool,
        onSelected: (_) {
          setState(() => _tool = tool);
          if (tool == EditorTool.export) _refreshExportPlan();
        },
      ),
    );
  }

  Widget _editPanel() {
    final clip = _selectedClip;
    if (clip == null) return const Text('No clip selected.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Selected clip', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(clip.name),
        Text(
          'Source: ${clip.sourcePath} · ${_fmt(clip.sourceDuration)}s'
          '${clip.isDemo ? ' (demo)' : ''}',
        ),
        const SizedBox(height: 16),
        Text('Trim start: ${_fmt(clip.trimStart)}s'),
        Semantics(
          label: 'Trim start',
          value: '${_fmt(clip.trimStart)} seconds',
          child: Slider(
            value: clip.trimStart.clamp(0, clip.sourceDuration).toDouble(),
            max: clip.sourceDuration == 0 ? 1 : clip.sourceDuration,
            onChanged: (v) => setState(() {
              final r = widget.core.clampTrim(clip, v, clip.trimEnd);
              clip.trimStart = r.start;
              clip.trimEnd = r.end;
              _clampPlayhead();
            }),
            onChangeEnd: (_) {
              _recordHistory();
              _refreshExportPlan();
            },
          ),
        ),
        Text('Trim end: ${_fmt(clip.trimEnd)}s'),
        Semantics(
          label: 'Trim end',
          value: '${_fmt(clip.trimEnd)} seconds',
          child: Slider(
            value: clip.trimEnd.clamp(0, clip.sourceDuration).toDouble(),
            max: clip.sourceDuration == 0 ? 1 : clip.sourceDuration,
            onChanged: (v) => setState(() {
              final r = widget.core.clampTrim(clip, clip.trimStart, v);
              clip.trimStart = r.start;
              clip.trimEnd = r.end;
              _clampPlayhead();
            }),
            onChangeEnd: (_) {
              _recordHistory();
              _refreshExportPlan();
            },
          ),
        ),
        Text(
          'Clip length on timeline: ${_fmt(clip.duration)}s · Total: ${_fmt(_total)}s',
        ),
        const SizedBox(height: 16),
        Text('Speed: ${clip.effectiveSpeed.toStringAsFixed(2)}x'),
        Slider(
          value: clip.effectiveSpeed,
          min: 0.25,
          max: 4,
          divisions: 15,
          label: '${clip.effectiveSpeed.toStringAsFixed(2)}x',
          onChanged: (v) => setState(() {
            clip.speed = v;
            _clampPlayhead();
          }),
          onChangeEnd: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        Text(
          'Volume: ${(clip.effectiveVolume * 100).round()}%'
          '${clip.effectiveVolume == 0 ? ' (muted)' : ''}',
        ),
        Slider(
          value: clip.effectiveVolume,
          min: 0,
          max: 2,
          divisions: 20,
          onChanged: (v) => setState(() => clip.volume = v),
          onChangeEnd: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const Text('Filter (applied on export)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final f in FilterPreset.values)
              ChoiceChip(
                label: Text(f.label),
                selected: clip.filter == f,
                onSelected: (_) {
                  setState(() => clip.filter = f);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Fade in: ${clip.fadeIn.toStringAsFixed(1)}s'),
        Slider(
          value: clip.fadeIn.clamp(0, 5).toDouble(),
          min: 0,
          max: 5,
          divisions: 10,
          onChanged: (v) => setState(() => clip.fadeIn = v),
          onChangeEnd: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        Text('Fade out: ${clip.fadeOut.toStringAsFixed(1)}s'),
        Slider(
          value: clip.fadeOut.clamp(0, 5).toDouble(),
          min: 0,
          max: 5,
          divisions: 10,
          onChanged: (v) => setState(() => clip.fadeOut = v),
          onChangeEnd: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('overlay-${clip.id}'),
          initialValue: clip.textOverlay,
          decoration: const InputDecoration(
            labelText: 'Text overlay (burned into export)',
            hintText: 'e.g. My vlog — Day 1',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => clip.textOverlay = v,
          onFieldSubmitted: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        if (clip.isImage) ...[
          const SizedBox(height: 12),
          Text('Photo duration: ${_fmt(clip.duration)}s'),
          Slider(
            value: clip.duration,
            min: 0.5,
            max: 60,
            divisions: 119,
            label: '${_fmt(clip.duration)}s',
            onChanged: (v) => setState(() {
              clip.imageDuration = v;
              _clampPlayhead();
            }),
            onChangeEnd: (_) {
              _recordHistory();
              _refreshExportPlan();
            },
          ),
        ],
        const SizedBox(height: 12),
        const Text('Rotate / flip (applied on export)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final deg in [0, 90, 180, 270])
              ChoiceChip(
                label: Text('$deg°'),
                selected: clip.rotationDeg == deg,
                onSelected: (_) {
                  setState(() => clip.rotationDeg = deg);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
            FilterChip(
              label: const Text('Flip H'),
              selected: clip.flipH,
              onSelected: (v) {
                setState(() => clip.flipH = v);
                _recordHistory();
                _refreshExportPlan();
              },
            ),
            FilterChip(
              label: const Text('Flip V'),
              selected: clip.flipV,
              onSelected: (v) {
                setState(() => clip.flipV = v);
                _recordHistory();
                _refreshExportPlan();
              },
            ),
          ],
        ),
        if (!clip.isImage)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reverse clip'),
            subtitle: const Text(
              'Plays the trim window backwards in export. FFmpeg '
              'buffers the whole window in memory — long clips are heavy.',
            ),
            value: clip.reversed,
            onChanged: (v) {
              setState(() => clip.reversed = v);
              _recordHistory();
              _refreshExportPlan();
            },
          ),
        const SizedBox(height: 12),
        Text('Background music', style: Theme.of(context).textTheme.titleSmall),
        if (_backgroundTrack == null)
          const Text('None — import music to mix under clip audio.')
        else ...[
          Text(_backgroundTrack!.name),
          Text(
            'Music volume: '
            '${(cleanVolume(_backgroundTrack!.volume) * 100).round()}%',
          ),
          Slider(
            value: cleanVolume(_backgroundTrack!.volume),
            min: 0,
            max: 2,
            divisions: 20,
            onChanged: (v) => setState(
              () => _backgroundTrack = _backgroundTrack!.copyWith(volume: v),
            ),
            onChangeEnd: (_) {
              _recordHistory();
              _refreshExportPlan();
            },
          ),
          OutlinedButton.icon(
            onPressed: () {
              setState(() => _backgroundTrack = null);
              _recordHistory();
              _refreshExportPlan();
            },
            icon: const Icon(Icons.music_off_outlined),
            label: const Text('Remove music'),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _importing ? null : _importPhoto,
              icon: const Icon(Icons.photo_outlined),
              label: const Text('Import photo'),
            ),
            FilledButton.icon(
              onPressed: _importing ? null : _importMusic,
              icon: const Icon(Icons.music_note_outlined),
              label: const Text('Import music'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _importing ? null : _importVideo,
          icon: const Icon(Icons.video_library_outlined),
          label: Text(_importing ? 'Importing…' : 'Import video'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Import reads the real duration from MP4/MOV/WAV metadata. '
          'Other containers arrive with the FFmpeg probe stage; unknown '
          'durations are never guessed.',
        ),
      ],
    );
  }

  Widget _captionsPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Caption cues',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            FilledButton.icon(
              onPressed: _addCue,
              icon: const Icon(Icons.add),
              label: const Text('Add cue'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_cues.isEmpty)
          const Text(
            'No captions yet. Add a cue, or generate them with Auto Caption in stage 2.',
          ),
        for (final cue in _cues)
          Card(
            child: ListTile(
              leading: const Icon(Icons.subtitles_outlined),
              title: Text(
                cue.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text('${_fmt(cue.start)}s → ${_fmt(cue.end)}s'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Edit cue',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _editCue(cue),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Delete cue',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      setState(() => _cues.remove(cue));
                      _recordHistory();
                      _refreshSrt();
                    },
                  ),
                ],
              ),
              onTap: () => setState(() {
                _playhead = cue.start;
                _clampPlayhead();
              }),
            ),
          ),
        const SizedBox(height: 12),
        Text('SRT preview', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: SelectableText(
            _cues.isEmpty ? '(no cues)' : _srtPreview,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
      ],
    );
  }

  void _addCue() {
    _cueCounter++;
    setState(() {
      // At the very end, shift the cue back so it still has real length
      // instead of becoming a zero-length cue.
      var start = _playhead;
      var end = _playhead + 2;
      if (_total > 0 && end > _total) {
        end = _total;
        start = (end - 2).clamp(0, _total).toDouble();
      }
      _cues.add(
        CaptionCue(
          id: 'cue-$_cueCounter',
          start: start,
          end: end,
          text: 'New caption',
        ),
      );
      _cues.sort((a, b) => a.start.compareTo(b.start));
    });
    _recordHistory();
    _refreshSrt();
  }

  Future<void> _editCue(CaptionCue cue) async {
    final controller = TextEditingController(text: cue.text);
    final maxTime = _total == 0 ? 1.0 : _total;
    var start = cue.start.clamp(0, maxTime).toDouble();
    var end = cue.end.clamp(0, maxTime).toDouble();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Edit caption cue'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  decoration: const InputDecoration(labelText: 'Text'),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                Text('Start: ${_fmt(start)}s'),
                Slider(
                  value: start,
                  max: maxTime,
                  onChanged: (v) => setLocal(() => start = v),
                ),
                Text('End: ${_fmt(end)}s'),
                Slider(
                  value: end,
                  max: maxTime,
                  onChanged: (v) => setLocal(() => end = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        cue.text = controller.text.trim().isEmpty
            ? cue.text
            : controller.text.trim();
        cue.start = start;
        cue.end = end > start
            ? end
            : (start + 0.5).clamp(0, maxTime).toDouble();
        if (cue.end <= cue.start) {
          cue.start = (cue.end - 0.5).clamp(0, maxTime).toDouble();
        }
        _cues.sort((a, b) => a.start.compareTo(b.start));
      });
      _recordHistory();
      _refreshSrt();
    }
    controller.dispose();
  }

  Widget _aiPanel(AiJobKind kind) {
    final job = aiJobs.firstWhere((j) => j.kind == kind);
    final scheme = Theme.of(context).colorScheme;
    final catalog = _models.catalogFor(kind);
    final anyInstalled = catalog.any(
      (m) => _models.stateOf(m.id) == ModelState.installed,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(switch (kind) {
              AiJobKind.autoCaption => Icons.record_voice_over_outlined,
              AiJobKind.backgroundRemove => Icons.auto_fix_high_outlined,
              AiJobKind.aiVoice => Icons.mic_outlined,
            }),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                job.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          color: scheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      anyInstalled
                          ? Icons.check_circle_outline
                          : Icons.download_outlined,
                      color: anyInstalled ? scheme.primary : scheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        anyInstalled
                            ? 'Model installed — ready offline'
                            : 'Model not installed yet',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Engine: ${job.engine}'),
                const SizedBox(height: 4),
                Text(job.modelRequirement),
                const SizedBox(height: 4),
                const Text(
                  'No API key, no per-use fee, no upload: the model runs on this device. '
                  'This panel is honest status only — Mm Cut never fakes an AI result.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final spec in catalog) ...[
          _modelRow(spec),
          const SizedBox(height: 8),
        ],
        const Text(
          'Models download once, are SHA-256-verified, then run offline. '
          'See docs/ai-models.md.',
        ),
        if (kind == AiJobKind.autoCaption) ...[
          const SizedBox(height: 16),
          _autoCaptionControls(),
        ],
        if (kind == AiJobKind.backgroundRemove) ...[
          const SizedBox(height: 16),
          _backgroundRemoveControls(),
        ],
        if (kind == AiJobKind.aiVoice) ...[
          const SizedBox(height: 16),
          _aiVoiceControls(),
        ],
      ],
    );
  }

  Widget _autoCaptionControls() {
    final blocker = _captionJob.blocker(models: _models, clips: _clips);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Generate captions',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final lang in CaptionLanguage.values)
              ChoiceChip(
                label: Text(lang.label),
                selected: _captionLanguage == lang,
                onSelected: _captioning
                    ? null
                    : (_) => setState(() => _captionLanguage = lang),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          // Enabled only when the model is installed AND a real
          // whisper runner is available; otherwise the exact blocker
          // is shown below. Cues are never fabricated.
          onPressed: blocker == null && !_captioning ? _runAutoCaption : null,
          icon: const Icon(Icons.subtitles_outlined),
          label: Text(_captioning ? 'Generating…' : 'Generate captions'),
        ),
        if (_captioning)
          TextButton.icon(
            onPressed: () => _captionJob.cancel(),
            icon: const Icon(Icons.stop_circle_outlined),
            label: const Text('Cancel'),
          ),
        const SizedBox(height: 8),
        Text(
          _captionStatus ??
              blocker ??
              'Ready: audio is extracted locally and transcribed '
                  'on-device. Burmese captions need review — Whisper '
                  'base makes errors on lower-resource languages.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _runAutoCaption() async {
    final blocker = _captionJob.blocker(models: _models, clips: _clips);
    if (blocker != null) {
      _snack(blocker);
      return;
    }
    setState(() {
      _captioning = true;
      _captionStatus = 'Extracting audio…';
    });
    try {
      final modelPath = await _models.installedPathOf('whisper-base');
      if (modelPath == null) {
        throw StateError('Whisper model file missing from cache.');
      }
      final cues = await _captionJob.run(
        clips: List.of(_clips),
        modelPath: modelPath,
        language: _captionLanguage,
        onProgress: (progress) {
          if (mounted) setState(() => _captionStatus = progress.stage);
        },
      );
      if (!mounted) return;
      setState(() {
        _cues
          ..clear()
          ..addAll(cues);
        _captionStatus =
            'Generated ${cues.length} cues — review and edit them '
            'in the Captions tab.';
      });
      _recordHistory();
      _refreshSrt();
      _snack('Auto captions generated: ${cues.length} cues.');
    } on AiJobCancelled {
      if (mounted) setState(() => _captionStatus = 'Auto caption cancelled.');
    } catch (error) {
      if (mounted) {
        setState(() => _captionStatus = 'Auto caption failed: $error');
      }
      _snack('Auto caption failed: $error');
    } finally {
      if (mounted) setState(() => _captioning = false);
    }
  }

  Widget _backgroundRemoveControls() {
    final blocker = _bgJob.blocker(models: _models, clips: _clips);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Remove background',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final style in BackgroundStyle.values)
              ChoiceChip(
                label: Text(style.label),
                selected: _bgStyle == style,
                onSelected: _removingBg
                    ? null
                    : (_) => setState(() => _bgStyle = style),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          // Enabled only when the u2netp model is installed AND a real
          // matting runner is available; otherwise the exact blocker
          // is shown below. A matte is never fabricated.
          onPressed: blocker == null && !_removingBg
              ? _runBackgroundRemove
              : null,
          icon: const Icon(Icons.auto_fix_high_outlined),
          label: Text(_removingBg ? 'Removing…' : 'Remove background'),
        ),
        if (_removingBg)
          TextButton.icon(
            onPressed: () => _bgJob.cancel(),
            icon: const Icon(Icons.stop_circle_outlined),
            label: const Text('Cancel'),
          ),
        const SizedBox(height: 8),
        Text(
          _bgStatus ??
              blocker ??
              'Ready: frames are matted on-device and composited over '
                  'the chosen background. Edges (hair, fingers) will '
                  'not match a green screen.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _runBackgroundRemove() async {
    final blocker = _bgJob.blocker(models: _models, clips: _clips);
    if (blocker != null) {
      _snack(blocker);
      return;
    }
    setState(() {
      _removingBg = true;
      _bgStatus = 'Extracting frames…';
    });
    try {
      final modelPath = await _models.installedPathOf('u2netp');
      if (modelPath == null) {
        throw StateError('u2netp model file missing from cache.');
      }
      final index = _selected.clamp(0, _clips.length - 1);
      final clip = _clips[index];
      final settings = _settings;
      final outputPath = await _bgJob.run(
        clip: clip,
        modelPath: modelPath,
        style: _bgStyle,
        width: settings.width,
        height: settings.height,
        fps: settings.fps,
        onProgress: (progress) {
          if (mounted) setState(() => _bgStatus = progress.stage);
        },
      );
      if (!mounted) return;
      setState(() {
        // The composited file replaces the selected clip on the
        // timeline; its length is the clip's trimmed window.
        _clips[index] = Clip(
          id: '${clip.id}-bg-removed',
          name: '${clip.name} (bg removed)',
          sourcePath: outputPath,
          sourceDuration: clip.duration,
        );
        _bgStatus =
            'Background removed — clip replaced on the timeline '
            '(${_bgStyle.label}). Output: $outputPath';
      });
      _recordHistory();
      _refreshExportPlan();
      _snack('Background removed.');
    } on AiJobCancelled {
      if (mounted) {
        setState(() => _bgStatus = 'Background removal cancelled.');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _bgStatus = 'Background removal failed: $error');
      }
      _snack('Background removal failed: $error');
    } finally {
      if (mounted) setState(() => _removingBg = false);
    }
  }

  Widget _aiVoiceControls() {
    final blocker = aiVoiceBlocker(
      models: _models,
      runner: _tts,
      voice: _voice,
      text: _voiceText.text,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Generate voice (offline Burmese TTS)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _voiceText,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'မြန်မာ / English text to speak…',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final voice in NaraVoice.values)
              ChoiceChip(
                label: Text(voice.label),
                selected: _voice == voice,
                onSelected: _synthesizing
                    ? null
                    : (_) => setState(() => _voice = voice),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          // Enabled only when text is present, the selected Nara voice
          // package is installed AND a real TTS runner is available;
          // otherwise the exact blocker is shown. Audio is never faked.
          onPressed: blocker == null && !_synthesizing ? _runAiVoice : null,
          icon: const Icon(Icons.mic_outlined),
          label: Text(_synthesizing ? 'Generating…' : 'Generate voice'),
        ),
        const SizedBox(height: 8),
        Text(
          _voiceStatus ??
              blocker ??
              'Ready: speech is synthesized on-device (Nara Mini v1, '
                  'Apache-2.0) and added to the timeline as a voice clip.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _runAiVoice() async {
    final blocker = aiVoiceBlocker(
      models: _models,
      runner: _tts,
      voice: _voice,
      text: _voiceText.text,
    );
    if (blocker != null) {
      _snack(blocker);
      return;
    }
    setState(() {
      _synthesizing = true;
      _voiceStatus = 'Synthesizing voice on-device…';
    });
    try {
      final modelPath = await _models.installedPathOf(_voice.modelId);
      if (modelPath == null) {
        throw StateError('${_voice.label} voice file missing from cache.');
      }
      _voiceCounter++;
      final wavPath = 'mm-cut-voice-$_voiceCounter.wav';
      await _tts.synthesize(
        modelPath: modelPath,
        voiceId: _voice.id,
        text: _voiceText.text,
        outputWavPath: wavPath,
        onProgress: (stage) {
          if (mounted) setState(() => _voiceStatus = stage);
        },
      );
      // Real duration only: probe the synthesized WAV, never guess.
      final probed = await _mediaProbe.probeDurationSeconds(
        MediaSource(path: wavPath),
      );
      final clip = voiceClipFromWav(
        id: 'voice-$_voiceCounter',
        wavPath: wavPath,
        durationSeconds: probed,
        voiceLabel: _voice.label,
      );
      if (!mounted) return;
      setState(() {
        _clips.add(clip);
        _voiceStatus =
            'Voice clip added (${clip.duration.toStringAsFixed(1)}s, '
            '${_voice.label}).';
      });
      _recordHistory();
      _refreshExportPlan();
      _snack('AI voice clip added to the timeline.');
    } catch (error) {
      if (mounted) {
        setState(() => _voiceStatus = 'Voice generation failed: $error');
      }
      _snack('Voice generation failed: $error');
    } finally {
      if (mounted) setState(() => _synthesizing = false);
    }
  }

  Widget _modelRow(ModelSpec spec) {
    final state = _models.stateOf(spec.id);
    final progress = _models.progressOf(spec.id);
    final failure = _models.failureOf(spec.id);
    final busy =
        state == ModelState.downloading || state == ModelState.verifying;
    final status = switch (state) {
      ModelState.notInstalled => 'Not installed',
      ModelState.downloading =>
        progress == null
            ? 'Downloading…'
            : 'Downloading ${(progress * 100).round()}%',
      ModelState.verifying => 'Verifying SHA-256…',
      ModelState.installed => 'Installed — ready offline',
      ModelState.failed => 'Failed: ${failure ?? 'unknown error'}',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              spec.displayName,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              '≈${spec.approxSizeMb} MB · ${spec.license}'
              '${spec.commercialUseAllowed ? '' : ' · non-commercial'}'
              ' · $status',
            ),
            if (busy) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: progress),
            ],
            if (!spec.installable) ...[
              const SizedBox(height: 4),
              Text(
                spec.unavailableReason!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.icon(
                  // Enabled only with a real pinned URL + checksum.
                  onPressed:
                      spec.installable && !busy && state != ModelState.installed
                      ? () => _installModel(spec)
                      : null,
                  icon: const Icon(Icons.download),
                  label: Text(
                    state == ModelState.installed
                        ? 'Installed'
                        : 'Install model',
                  ),
                ),
                if (state == ModelState.installed) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () async {
                      await _models.remove(spec.id);
                      if (mounted) setState(() {});
                    },
                    child: const Text('Remove'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _installModel(ModelSpec spec) async {
    try {
      await _models.install(spec.id);
      _snack('${spec.displayName} installed — ready offline.');
    } catch (error) {
      _snack('Install failed: $error');
    }
    if (mounted) setState(() {});
  }

  /// Real FFmpeg export: builds the plan through the gateway, runs it
  /// with the platform executor, streams real progress. Demo clips
  /// cannot export (they have no real file) — said plainly, not faked.
  Future<void> _runExport() async {
    if (_exporting) return;
    if (_clips.any((c) => c.isDemo)) {
      _snack(
        'Demo clips cannot be exported — import a real video first, '
        'then delete the demo clips.',
      );
      return;
    }
    String? burnInSrtPath;
    if (_burnCaptions) {
      if (_cues.isEmpty) {
        _snack(
          'Caption burn-in is on but there are no cues — add captions '
          'first, or turn burn-in off.',
        );
        return;
      }
      burnInSrtPath = await writeTempTextFile(
        'mm-cut-captions.srt',
        widget.core.captionsToSrt(_cues),
      );
      if (burnInSrtPath == null) {
        _snack(
          'Caption burn-in needs the native app (web cannot write the '
          'SRT file or run FFmpeg). Nothing was exported.',
        );
        return;
      }
    }
    final plan = await _gateway.exportPlan(
      _clips,
      _settings,
      'mm-cut-export.mp4',
      burnInSrtPath: burnInSrtPath,
    );
    if (!mounted) return;
    setState(() {
      _exporting = true;
      _exportFraction = null;
      _exportStatus = 'Starting FFmpeg…';
    });
    try {
      await for (final progress in _exportExecutor.run(
        plan,
        totalDurationSeconds: _total,
      )) {
        if (!mounted) return;
        setState(() {
          _exportFraction = progress.fraction;
          _exportStatus = progress.message;
          if (progress.isTerminal) _exporting = false;
        });
        if (progress.state == ExportState.completed) {
          _snack('Export complete: ${progress.outputPath}');
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportStatus = 'Export failed: $error';
      });
    }
  }

  Widget _exportPanel() {
    final settings = settingsFor(_aspect, _exportHeight, fitMode: _fitMode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Export', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        Text(
          'Aspect: ${_aspect.label} · Resolution: ${settings.width}×${settings.height} · ${settings.fps} fps',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final h in [720, 1080, 1920])
              ChoiceChip(
                label: Text('${h}p'),
                selected: _exportHeight == h,
                onSelected: (_) {
                  setState(() => _exportHeight = h);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Frame fill'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final m in FitMode.values)
              ChoiceChip(
                label: Text(m.label),
                selected: _fitMode == m,
                onSelected: (_) {
                  setState(() => _fitMode = m);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Burn captions into video'),
          subtitle: Text(
            _cues.isEmpty
                ? 'No caption cues yet — add or generate captions first.'
                : '${_cues.length} cues burned in with the subtitles '
                      'filter (system font; Burmese glyphs depend on '
                      'installed fonts).',
          ),
          value: _burnCaptions,
          onChanged: (v) {
            setState(() => _burnCaptions = v);
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const SizedBox(height: 12),
        const Row(
          children: [
            Icon(Icons.block, size: 18),
            SizedBox(width: 6),
            Expanded(child: Text('Watermark: never. Export is free, always.')),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Export plan (FFmpeg, generated by the core)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: SelectableText(
            _exportPlanText,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
          ),
        ),
        const SizedBox(height: 12),
        Text('Core: $_coreVersionLabel'),
        const SizedBox(height: 4),
        Text(_exportExecutor.statusLabel),
        if (_exporting || _exportStatus != null) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _exporting ? _exportFraction : 1),
          const SizedBox(height: 6),
          Text(_exportStatus ?? ''),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton.icon(
              onPressed: _exporting ? null : _runExport,
              icon: const Icon(Icons.ios_share),
              label: const Text('Export video'),
            ),
            if (_exporting) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => _exportExecutor.cancel(),
                icon: const Icon(Icons.stop),
                label: const Text('Cancel'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
