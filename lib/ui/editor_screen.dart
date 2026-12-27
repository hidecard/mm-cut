import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ai_jobs.dart';
import '../core/beat_detection.dart';
import '../core/beat_detection_factory.dart';
import '../core/app_paths.dart';
import '../core/ai_voice.dart';
import '../core/auto_caption.dart';
import '../core/background_remove.dart';
import '../core/bridge_core_service.dart';
import '../core/core_service.dart';
import '../core/draft_store.dart';
import '../core/export_executor.dart';
import '../core/export_output.dart';
import '../core/export_output_factory.dart';
import '../core/export_executor_factory.dart';
import '../core/file_picker_media_picker.dart';
import '../core/image_bytes.dart';
import '../core/media_import.dart';
import '../core/media_probe_factory.dart';
import '../core/model_manager.dart';
import '../core/model_manager_factory.dart';
import '../core/models.dart';
import '../core/music_cache.dart';
import '../core/music_library.dart';
import '../core/project_file.dart';
import '../core/project_templates.dart';
import '../core/project_store.dart';
import '../core/project_store_factory.dart';
import '../core/silence_cut.dart';
import '../core/voice_recorder.dart';
import '../core/voice_recorder_factory.dart';
import '../core/temp_text_file.dart';
import '../core/sidecar.dart';
import '../core/sidecar_factory.dart';
import 'design_system.dart';
import 'preview_frame.dart';
import 'preview_audio.dart';
import 'preview_transition.dart';
import 'preview_player.dart';
import 'preview_player_factory.dart';
import 'theme.dart';

enum EditorTool {
  edit,
  captions,
  audio,
  autoCaption,
  aiRemove,
  aiVoice,
  export,
}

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
    this.silenceDetector,
    this.previewPlayerFactory,
    this.musicLoopWriter,
    this.draftStore,
    this.exportOutput,
    this.voiceRecorder,
    this.beatAnalyzer,
    this.initialProject,
    this.projectName,
    this.onAutosaveProject,
    this.isDark = true,
    this.onToggleTheme,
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

  /// Injectable for tests; defaults to located-FFmpeg silencedetect.
  final SilenceDetector? silenceDetector;

  /// Injectable for tests; defaults to the platform decoder
  /// (Android/iOS/macOS) with honest thumbnail fallback where
  /// decoded playback is unavailable (web / decoder failure).
  final PreviewPlayerFactory? previewPlayerFactory;

  /// Injectable for tests; defaults to generating the procedural
  /// loop WAV into the temp cache (null on web).
  final MusicLoopWriter? musicLoopWriter;

  /// Injectable for tests; production passes the platform draft
  /// store from main(). Null means autosave is off (web/tests).
  final DraftStore? draftStore;

  /// Injectable for tests; defaults to the platform gallery /
  /// share / open-folder service.
  final ExportOutputService? exportOutput;

  /// Injectable for tests; defaults to the Android microphone
  /// recorder (honest unavailable on desktop/web).
  final VoiceRecorder? voiceRecorder;

  /// Injectable for tests; defaults to WAV/FFmpeg beat analysis.
  final BeatAnalyzer? beatAnalyzer;

  /// Project opened from the home screen (null = demo timeline /
  /// legacy draft restore).
  final MmCutProject? initialProject;

  /// Name shown in the top bar when opened from home.
  final String? projectName;

  /// Autosave sink for the home-screen library entry; takes
  /// precedence over [draftStore] when set.
  final Future<void> Function(String projectJson)? onAutosaveProject;

  /// Dark editor theme is the default; toggle switches to light.
  final bool isDark;
  final VoidCallback? onToggleTheme;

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
  int _selectedKeyframe = 0;
  double _playhead = 0;
  bool _playing = false;
  Timer? _timer;

  /// Decoded preview playback, created lazily on first playable
  /// clip so demo/photo timelines never touch the platform decoder.
  PreviewPlayerController? _previewPlayer;
  String? _previewClipId;
  bool _previewReady = false;
  bool _previewOpening = false;
  String? _previewFailedClipId;
  String _previewStatus = 'Thumbnail preview';
  int _previewGeneration = 0;
  double? _previewAppliedSpeed;
  double? _previewAppliedVolume;
  bool? _previewAppliedPlaying;

  /// Multi-track preview audio players, one per audio track id
  /// (v0.3.0). Reuses the preview decoder as an audio-only player;
  /// failures are silent in preview (export still mixes) but
  /// counted in [_previewAudioStatus] so the UI stays honest.
  final Map<String, PreviewPlayerController> _previewAudio = {};
  final Set<String> _previewAudioOpening = {};
  final Set<String> _previewAudioFailed = {};
  final Map<String, double> _previewAudioVolume = {};
  final Map<String, bool> _previewAudioPlaying = {};
  String? _previewAudioStatus;
  AspectPreset _aspect = AspectPreset.vertical;
  EditorTool _tool = EditorTool.edit;
  bool _panelOpen = true;
  EditorTool _aiTool = EditorTool.autoCaption;
  double _timelineZoom = 1;
  String _effectQuery = '';
  bool _effectMatches(String label) =>
      _effectQuery.trim().isEmpty ||
      label.toLowerCase().contains(_effectQuery.trim().toLowerCase());
  int _exportHeight = 1920;
  int _exportFps = 30;
  AudioEqPreset _audioEq = AudioEqPreset.none;
  bool _loudnorm = false;
  String _overlayPath = '';
  OverlayPosition _overlayPosition = OverlayPosition.bottomRight;
  double _overlayScale = 0.25;
  double _overlayStart = 0;
  double _overlayDuration = 0;

  /// Bumped when overlay/background path is set by picker/clear so
  /// the path TextFormFields (initialValue-based) refresh.
  int _pathFieldEpoch = 0;
  String? _captionImportStatus;
  FitMode _fitMode = FitMode.pad;
  bool _burnCaptions = false;
  CaptionStylePreset _captionStyle = CaptionStylePreset.classic;
  late final SilenceDetector _silenceDetector =
      widget.silenceDetector ?? createDefaultSilenceDetector();
  double _silenceMinDuration = 0.5;
  bool _detectingSilence = false;
  String? _silenceStatus;
  ({String clipId, SilenceCutResult result})? _silenceSuggestion;
  final List<AudioTrack> _audioTracks = [];
  int _trackCounter = 0;
  bool _duckMusic = true;
  late final VoiceRecorder _voiceRecorder =
      widget.voiceRecorder ?? createDefaultVoiceRecorder();
  late final BeatAnalyzer _beatAnalyzer =
      widget.beatAnalyzer ?? createDefaultBeatAnalyzer();
  bool _recordingVoice = false;
  double _recordElapsed = 0;
  double _recordStartPlayhead = 0;
  Timer? _recordTimer;
  String? _voiceoverStatus;
  final Set<String> _detectingBeats = {};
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
  String? _lastExportPath;
  String? _galleryLocation;
  late final ExportOutputService _exportOutput =
      widget.exportOutput ?? createDefaultExportOutput();

  /// Autosave draft state. [_draftReady] gates saving until the
  /// launch restore attempt finished, so a slow load cannot be
  /// overwritten by (or overwrite) the user's first edits.
  Timer? _autosaveTimer;
  bool _draftReady = false;
  bool _editedBeforeRestore = false;
  bool _draftRestored = false;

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
    final initial = widget.initialProject;
    if (initial != null) {
      _assignProject(initial);
      _draftReady = true;
    }
    _history.record(_snapshot());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncPreviewPlayer();
    });
    _refreshCoreVersion();
    _refreshSrt();
    if (widget.initialProject == null) _restoreDraft();
  }

  /// Restore the autosaved draft (if any) on launch. A corrupt or
  /// unreadable draft is ignored — the editor starts fresh rather
  /// than crashing. Edits made before the load finished win.
  Future<void> _restoreDraft() async {
    final store = widget.draftStore;
    if (store == null) {
      _draftReady = true;
      return;
    }
    try {
      final json = await store.loadDraft();
      if (!mounted) return;
      if (json != null && !_editedBeforeRestore) {
        final project = MmCutProject.decode(json);
        if (!mounted) return;
        _applyProject(project);
        _history.record(_snapshot());
        setState(() => _draftRestored = true);
      }
    } catch (_) {
      // Corrupt draft: keep the fresh project.
    } finally {
      _draftReady = true;
    }
  }

  /// Debounced autosave: every recorded change (the same hook
  /// undo/redo uses) schedules one draft write 800ms later.
  void _scheduleAutosave() {
    if (widget.draftStore == null && widget.onAutosaveProject == null) {
      return;
    }
    if (!_draftReady) {
      _editedBeforeRestore = true;
      return;
    }
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 800), () async {
      try {
        final json = _snapshot().encode();
        if (widget.onAutosaveProject != null) {
          await widget.onAutosaveProject!(json);
        } else {
          await widget.draftStore!.saveDraft(json);
        }
      } catch (_) {
        // Autosave is best-effort; explicit project save still works.
      }
    });
  }

  Future<void> _clearDraft() async {
    _autosaveTimer?.cancel();
    await widget.draftStore?.clearDraft();
    if (!mounted) return;
    setState(() => _draftRestored = false);
    _snack('Draft cleared. New edits will autosave a fresh draft.');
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
    fps: _exportFps,
    audioEq: _audioEq,
    loudnorm: _loudnorm,
    overlayPath: _overlayPath,
    overlayPosition: _overlayPosition,
    overlayScale: _overlayScale,
    overlayStart: _overlayStart,
    overlayDuration: _overlayDuration,
    fitMode: _fitMode,
    burnCaptions: _burnCaptions,
    captionStyle: _captionStyle,
    audioTracks: List.of(_audioTracks),
    duckMusic: _duckMusic,
    duckRanges: [
      for (final cue in _cues)
        if (cue.end > cue.start) DuckRange(cue.start, cue.end),
    ],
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
  CaptionLanguage _captionLanguage = CaptionLanguage.burmese;
  // Burmese fine-tune is the recommended/default caption model;
  // stock multilingual models stay selectable for English.
  String _captionModelId = freecocoModelId;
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
  double _voiceSpeed = 1.0;
  double _voicePitch = 0.0;

  double get _total => widget.core.totalDuration(_clips);
  Clip? get _selectedClip =>
      _clips.isEmpty ? null : _clips[_selected.clamp(0, _clips.length - 1)];

  @override
  void dispose() {
    _voiceText.dispose();
    _timer?.cancel();
    _recordTimer?.cancel();
    _voiceRecorder.cancel();
    _autosaveTimer?.cancel();
    _previewGeneration++;
    _previewPlayer?.dispose();
    _previewPlayer = null;
    for (final player in _previewAudio.values) {
      player.dispose();
    }
    _previewAudio.clear();
    _exportExecutor.cancel();
    super.dispose();
  }

  void _togglePlay() {
    if (_total <= 0) return;
    _previewFailedClipId = null; // Play retries a failed decoder open.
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
        _syncPreviewPlayer();
      });
    }
    _syncPreviewPlayer();
  }

  /// Clip under the playhead + timeline-local time into it.
  /// Start times honour transition overlaps.
  ({Clip? clip, double localTime}) _playheadClip() {
    final index = widget.core.clipIndexAt(_clips, _playhead);
    if (index < 0) return (clip: _selectedClip, localTime: 0);
    final starts = widget.core.clipStartTimes(_clips);
    final clip = _clips[index];
    return (
      clip: clip,
      localTime: (_playhead - starts[index]).clamp(0.0, clip.duration),
    );
  }

  /// Keep decoded playback on the playhead clip: open on clip
  /// change, apply clip speed/volume, seek on drift/scrub, play or
  /// pause with the timeline. Any failure falls back to the
  /// thumbnail preview with the reason in [_previewStatus].
  /// Keep music/voice tracks audible in preview, synced to the
  /// playhead (v0.3.0). Called on every playhead tick/scrub via
  /// [_syncPreviewPlayer]; ducking approximates export (see
  /// preview_audio.dart). A track whose decoder fails is skipped
  /// in preview only — export mixing is unaffected.
  void _syncPreviewAudio() {
    final tracks = _audioTracks
        .where((t) => t.sourcePath.trim().isNotEmpty)
        .take(previewAudioMaxTracks)
        .toList();
    final ids = {for (final t in tracks) t.id};
    for (final id in _previewAudio.keys.toList()) {
      if (!ids.contains(id)) {
        _previewAudio.remove(id)?.dispose();
        _previewAudioVolume.remove(id);
        _previewAudioPlaying.remove(id);
        _previewAudioFailed.remove(id);
      }
    }
    final ducked = previewMusicDucked(
      tracks: tracks,
      duckMusic: _duckMusic,
      duckRanges: [
        for (final cue in _cues)
          if (cue.end > cue.start) DuckRange(cue.start, cue.end),
      ],
      playhead: _playhead,
    );
    for (final track in tracks) {
      var player = _previewAudio[track.id];
      if (player == null) {
        if (_previewAudioFailed.contains(track.id) ||
            _previewAudioOpening.contains(track.id)) {
          continue;
        }
        player = (widget.previewPlayerFactory ?? createDefaultPreviewPlayer)();
        _previewAudio[track.id] = player;
        _previewAudioOpening.add(track.id);
        player
            .open(track.sourcePath)
            .then((_) {
              _previewAudioOpening.remove(track.id);
              if (mounted) _syncPreviewAudio();
            })
            .catchError((Object _) {
              _previewAudioOpening.remove(track.id);
              _previewAudioFailed.add(track.id);
              _previewAudio.remove(track.id)?.dispose();
              if (mounted) {
                setState(
                  () => _previewAudioStatus =
                      'Preview audio unavailable for '
                      '${_previewAudioFailed.length} track(s) — '
                      'export still mixes them.',
                );
              }
            });
        continue;
      }
      if (!player.isReady) continue;
      final active = previewTrackActive(track, _playhead);
      final volume = previewTrackVolume(
        track,
        ducked: ducked,
        playhead: _playhead,
      );
      if (_previewAudioVolume[track.id] != volume) {
        _previewAudioVolume[track.id] = volume;
        player.setVolume(volume);
      }
      final expected = previewTrackSourceTime(track, _playhead);
      final actual = player.position.inMilliseconds / 1000;
      if (active &&
          previewNeedsSeek(
            expectedSeconds: expected,
            actualSeconds: actual,
            playing: _playing,
          )) {
        player.seekTo(Duration(milliseconds: (expected * 1000).round()));
      }
      final shouldPlay = _playing && active;
      if (_previewAudioPlaying[track.id] != shouldPlay) {
        _previewAudioPlaying[track.id] = shouldPlay;
        if (shouldPlay) {
          player.play();
        } else {
          player.pause();
        }
      }
    }
    if (_audioTracks.length > previewAudioMaxTracks &&
        _previewAudioStatus == null &&
        mounted) {
      _previewAudioStatus =
          'Preview plays the first $previewAudioMaxTracks audio '
          'tracks; export mixes all ${_audioTracks.length}.';
    }
  }

  void _syncPreviewPlayer() {
    _syncPreviewAudio();
    final (:clip, :localTime) = _playheadClip();
    if (clip == null) {
      _previewPlayer?.pause();
      return;
    }
    final blocker = previewPlaybackBlocker(clip);
    if (blocker != null) {
      _previewPlayer?.pause();
      _previewAppliedPlaying = false;
      if (_previewReady || _previewClipId != clip.id) {
        setState(() {
          _previewReady = false;
          _previewClipId = clip.id;
          _previewStatus = 'Thumbnail preview — $blocker';
        });
      }
      return;
    }
    final player = _previewPlayer ??=
        (widget.previewPlayerFactory ?? createDefaultPreviewPlayer)();
    if (!player.isReady || player.openedPath != clip.sourcePath) {
      if (_previewOpening || _previewFailedClipId == clip.id) return;
      _previewOpening = true;
      _previewClipId = clip.id;
      _previewReady = false;
      _previewAppliedSpeed = null;
      _previewAppliedVolume = null;
      _previewAppliedPlaying = null;
      final generation = ++_previewGeneration;
      player
          .open(clip.sourcePath)
          .then((_) {
            _previewOpening = false;
            if (!mounted || generation != _previewGeneration) return;
            setState(() {
              _previewReady = true;
              _previewStatus =
                  'Decoded playback — speed/volume applied '
                  '(volume caps at 100% in preview)';
            });
            _applyPreviewPlayerState(clip, localTime, forceSeek: true);
          })
          .catchError((Object e) {
            _previewOpening = false;
            _previewFailedClipId = clip.id;
            if (!mounted || generation != _previewGeneration) return;
            setState(() {
              _previewReady = false;
              _previewStatus =
                  'Thumbnail preview — decoded playback unavailable: $e';
            });
          });
      return;
    }
    _previewClipId = clip.id;
    if (!_previewReady) {
      setState(() => _previewReady = true);
    }
    _applyPreviewPlayerState(clip, localTime);
  }

  void _applyPreviewPlayerState(
    Clip clip,
    double localTime, {
    bool forceSeek = false,
  }) {
    final player = _previewPlayer;
    if (player == null || !player.isReady) return;
    final speed = clip.effectiveSpeed;
    if (_previewAppliedSpeed != speed) {
      _previewAppliedSpeed = speed;
      player.setSpeed(speed);
    }
    final volume = previewPlayerVolume(clip);
    if (_previewAppliedVolume != volume) {
      _previewAppliedVolume = volume;
      player.setVolume(volume);
    }
    final expected = previewSourceTime(clip, localTime);
    final actual = player.position.inMilliseconds / 1000;
    if (forceSeek ||
        previewNeedsSeek(
          expectedSeconds: expected,
          actualSeconds: actual,
          playing: _playing,
        )) {
      player.seekTo(Duration(milliseconds: (expected * 1000).round()));
    }
    if (_previewAppliedPlaying != _playing) {
      _previewAppliedPlaying = _playing;
      if (_playing) {
        player.play();
      } else {
        player.pause();
      }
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
    captionStyle: _captionStyle,
    selectedIndex: _selected,
    audioTracks: List.of(_audioTracks),
    duckMusic: _duckMusic,
    exportFps: _exportFps,
    audioEq: _audioEq,
    loudnorm: _loudnorm,
    overlayPath: _overlayPath,
    overlayPosition: _overlayPosition,
    overlayScale: _overlayScale,
    overlayStart: _overlayStart,
    overlayDuration: _overlayDuration,
  );

  void _recordHistory() {
    _history.record(_snapshot());
    _scheduleAutosave();
  }

  /// Assign project fields without setState (initState-safe).
  void _assignProject(MmCutProject project) {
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
    _captionStyle = project.captionStyle;
    _duckMusic = project.duckMusic;
    _exportFps = project.exportFps;
    _audioEq = project.audioEq;
    _loudnorm = project.loudnorm;
    _overlayPath = project.overlayPath;
    _overlayPosition = project.overlayPosition;
    _overlayScale = project.overlayScale;
    _overlayStart = project.overlayStart;
    _overlayDuration = project.overlayDuration;
    _pathFieldEpoch++;
    _audioTracks
      ..clear()
      ..addAll(project.audioTracks);
    // Legacy single background track migrates into the track list.
    final legacy = project.backgroundTrack;
    if (legacy != null &&
        !_audioTracks.any((t) => t.sourcePath == legacy.sourcePath)) {
      _audioTracks.insert(
        0,
        AudioTrack(
          id: 'background',
          name: legacy.name,
          sourcePath: legacy.sourcePath,
          volume: legacy.volume,
          sourceDuration: legacy.sourceDuration,
        ),
      );
    }
    _selected = _clips.isEmpty
        ? 0
        : project.selectedIndex.clamp(0, _clips.length - 1);
    _playhead = _playhead.clamp(0, _total);
  }

  void _applyProject(MmCutProject project) {
    setState(() => _assignProject(project));
    _refreshSrt();
    _refreshExportPlan();
    _scheduleAutosave();
  }

  /// One-tap template: aspect/captions/look + bundled music loop.
  Future<void> _applyTemplate(ProjectTemplate template) async {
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
    if (!mounted) return;
    _applyProject(template.apply(_snapshot(), musicTrack: track));
    _recordHistory();
    _snack(
      track == null
          ? 'Template applied: ${template.label}. Bundled music '
                'needs the native app (web cannot write the loop).'
          : 'Template applied: ${template.label} · ${template.burmeseLabel}',
    );
  }

  Widget _templateChips({bool collapsed = false}) {
    final chips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final t in projectTemplates)
          ActionChip(
            avatar: const Icon(Icons.dashboard_customize, size: 16),
            label: Text(t.label),
            onPressed: () => _applyTemplate(t),
          ),
      ],
    );
    if (collapsed) {
      // CapCut order: selected-clip controls first, templates are
      // one tap away instead of burying trim/speed below the fold.
      return ExpansionTile(
        leading: const Icon(Icons.dashboard_customize_outlined),
        title: const Text('Templates · ပုံစံများ'),
        subtitle: const Text('One tap: aspect, captions, look + music'),
        children: [
          Align(alignment: Alignment.centerLeft, child: chips),
          const SizedBox(height: MmSpace.sm),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Templates · ပုံစံများ',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        chips,
        const SizedBox(height: 16),
      ],
    );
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

  /// Pick PIP overlay media (photo or video) via the same media
  /// picker as clip import; the path field stays editable/clearable.
  Future<void> _pickOverlay({required bool photo}) async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final source = photo
          ? await _mediaPicker.pickPhoto()
          : await _mediaPicker.pickVideo();
      if (source == null || !mounted) return;
      setState(() {
        _overlayPath = source.path;
        _pathFieldEpoch++;
      });
      _recordHistory();
      _refreshExportPlan();
      _snack('PIP overlay set: ${source.name} (export only).');
    } catch (error) {
      if (mounted) _snack('Overlay pick failed: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Pick background media for [clip]'s chroma/mask composite.
  Future<void> _pickBackground(Clip clip, {required bool photo}) async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final source = photo
          ? await _mediaPicker.pickPhoto()
          : await _mediaPicker.pickVideo();
      if (source == null || !mounted) return;
      setState(() {
        clip.backgroundPath = source.path;
        _pathFieldEpoch++;
      });
      _recordHistory();
      _refreshExportPlan();
      _snack(
        'Background set for ${clip.name}: ${source.name} '
        '(composited in export).',
      );
    } catch (error) {
      if (mounted) _snack('Background pick failed: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Music import: background track mixed under clip audio in export,
  /// looped to cover the timeline. Volume slider in the edit panel.
  Future<void> _importMusic() => _importAudioTrack(AudioTrackKind.music);

  Future<void> _importVoice() => _importAudioTrack(AudioTrackKind.voice);

  Future<void> _importAudioTrack(AudioTrackKind kind) async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final source = await _mediaPicker.pickAudio();
      if (source == null || !mounted) return;
      final info = await _mediaProbe.probeInfo(source);
      if (!mounted) return;
      final bg = backgroundTrackFromSource(
        source,
        durationSeconds: info.durationSeconds,
        volume: kind == AudioTrackKind.voice ? 1 : 0.5,
      );
      final track = AudioTrack(
        id: 'track-${++_trackCounter}',
        name: bg.name,
        sourcePath: bg.sourcePath,
        kind: kind,
        volume: bg.volume,
        startOffset: kind == AudioTrackKind.voice ? _playhead : 0,
        loop: kind == AudioTrackKind.music,
        sourceDuration: bg.sourceDuration,
      );
      setState(() => _audioTracks.add(track));
      _recordHistory();
      _refreshExportPlan();
      _snack(
        '${kind.label} track added: ${track.name} — '
        'offset/volume in Edit.',
      );
    } catch (error) {
      if (mounted) _snack('Music import failed: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Bundled procedural loop: generated on-device into the cache
  /// (no download, no copyrighted audio), added as a looping
  /// music track.
  Future<void> _addBundledMusic(BundledLoop loop) async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final writer = widget.musicLoopWriter ?? writeBundledLoop;
      final path = await writer(loop);
      if (!mounted) return;
      if (path == null) {
        _snack(
          'Bundled music needs the native app — web cannot write '
          'the generated loop file.',
        );
        return;
      }
      final track = AudioTrack(
        id: 'track-${++_trackCounter}',
        name: '${loop.name} (bundled loop)',
        sourcePath: path,
        kind: AudioTrackKind.music,
        volume: 0.5,
        loop: true,
        sourceDuration: loop.durationSeconds,
      );
      setState(() => _audioTracks.add(track));
      _recordHistory();
      _refreshExportPlan();
      _snack('Music track added: ${loop.name} — offset/volume in Edit.');
    } catch (error) {
      if (mounted) _snack('Bundled music failed: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  // ---------- Voiceover recording + beat markers ----------
  Future<void> _toggleVoiceover() async {
    if (_recordingVoice) {
      _recordTimer?.cancel();
      setState(() {
        _recordingVoice = false;
        _voiceoverStatus = 'Saving voiceover…';
      });
      try {
        final rec = await _voiceRecorder.stop();
        if (!mounted) return;
        if (rec == null) {
          setState(
            () => _voiceoverStatus = 'Recording too short — nothing added.',
          );
          return;
        }
        final track = AudioTrack(
          id: 'track-${++_trackCounter}',
          name: 'Voiceover ${_fmt(rec.durationSeconds)}s',
          sourcePath: rec.path,
          kind: AudioTrackKind.voice,
          volume: 1,
          startOffset: _recordStartPlayhead,
          loop: false,
          sourceDuration: rec.durationSeconds,
        );
        setState(() {
          _audioTracks.add(track);
          _voiceoverStatus =
              'Voiceover added at ${_fmt(track.startOffset)}s '
              '(${_fmt(rec.durationSeconds)}s). Music auto-ducks '
              'under it in export.';
        });
        _recordHistory();
        _refreshExportPlan();
      } catch (error) {
        if (mounted) {
          setState(() => _voiceoverStatus = 'Voiceover failed: $error');
        }
      }
      return;
    }
    try {
      await _voiceRecorder.start();
      if (!mounted) return;
      setState(() {
        _recordingVoice = true;
        _recordElapsed = 0;
        _recordStartPlayhead = _playhead;
        _voiceoverStatus = 'Recording… tap Stop when done. · အသံဖမ်းနေသည်';
      });
      _recordTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (mounted) setState(() => _recordElapsed += 0.1);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _voiceoverStatus = 'Cannot record: $error');
        _snack('Cannot record: $error', error: true);
      }
    }
  }

  Future<void> _detectBeats(AudioTrack track) async {
    if (_detectingBeats.contains(track.id)) return;
    setState(() => _detectingBeats.add(track.id));
    try {
      final beats = await _beatAnalyzer.beatsFor(track.sourcePath);
      if (!mounted) return;
      setState(() {
        track.beatMarkers = beats;
        _detectingBeats.remove(track.id);
      });
      _recordHistory();
      _snack(
        beats.isEmpty
            ? 'No strong beats found in ${track.name} — quiet or '
                  'legato music may have none to detect.'
            : '${beats.length} beat markers found in ${track.name}. '
                  'Use Snap split to beat.',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _detectingBeats.remove(track.id));
      _snack('Beat detection failed: $error', error: true);
    }
  }

  /// Move the playhead to the nearest beat of [track] and split.
  Future<void> _snapSplitToBeat(AudioTrack track) async {
    final beats = timelineBeats(
      markers: track.beatMarkers,
      offset: track.startOffset,
      loop: track.loop,
      loopDuration: track.sourceDuration,
      totalDuration: _total,
    );
    final target = nearestBeat(beats, _playhead);
    if (target == null) {
      _snack('No beat markers on the timeline for ${track.name}.');
      return;
    }
    setState(() => _playhead = target);
    _syncPreviewPlayer();
    await _split();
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

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    showMmSnack(context, message, error: error);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Landscape phones get the side-by-side layout too; a short portrait
    // window scrolls instead of overflowing.
    final isDesktop =
        size.width >= MmBreakpoints.expanded ||
        (size.width >= 640 && size.height < 560);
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
            leading: Navigator.of(context).canPop()
                ? IconButton(
                    tooltip: 'Back to projects · ပရောဂျက်များသို့',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () async {
                      // Flush autosave before leaving home.
                      _autosaveTimer?.cancel();
                      try {
                        final json = _snapshot().encode();
                        if (widget.onAutosaveProject != null) {
                          await widget.onAutosaveProject!(json);
                        } else {
                          await widget.draftStore?.saveDraft(json);
                        }
                      } catch (_) {}
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  )
                : null,
            titleSpacing: 12,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (size.width >= 600)
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.movie_filter_outlined,
                      color: Theme.of(context).colorScheme.onPrimary,
                      size: 22,
                    ),
                  ),
                if (size.width >= 600) const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.projectName ?? 'Mm Cut',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (size.width >= 1000)
                        Text(
                          widget.projectName == null
                              ? 'Untitled project · Free · On-device'
                              : 'Mm Cut · Free · On-device',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                                fontSize: 11,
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
                tooltip: 'Undo (Ctrl+Z)',
                onPressed: _history.canUndo ? _undo : null,
                icon: const Icon(Icons.undo),
              ),
              IconButton(
                tooltip: 'Redo (Ctrl+Shift+Z)',
                onPressed: _history.canRedo ? _redo : null,
                icon: const Icon(Icons.redo),
              ),
              if (size.width >= 900) ...[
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
              ],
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
              const SizedBox(width: 2),
              Tooltip(
                message: 'Export video · ထုတ်ယူရန်',
                child: FilledButton.icon(
                  onPressed: () => _selectTool(EditorTool.export),
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: Text(
                    size.width < MmBreakpoints.compact
                        ? ''
                        : (size.width < 600 ? 'Export' : 'Export video'),
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(MmSpace.touch, MmSpace.touch),
                    padding: EdgeInsets.symmetric(
                      horizontal: size.width < MmBreakpoints.compact
                          ? 6
                          : (size.width < 600 ? 12 : 18),
                    ),
                  ),
                ),
              ),
              SizedBox(width: size.width < MmBreakpoints.compact ? 6 : 12),
            ],
          ),
          body: Column(
            children: [
              if (_draftRestored) _draftBanner(),
              Expanded(
                child: isDesktop
                    ? _desktopLayout()
                    : (size.height < 560 ? _scrollLayout() : _phoneLayout()),
              ),
            ],
          ),
          bottomNavigationBar: isDesktop ? null : _bottomToolBar(),
        ),
      ),
    );
  }

  Widget _draftBanner() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.secondaryContainer,
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Row(
        children: [
          Icon(Icons.restore, size: 18, color: scheme.onSecondaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Draft restored — autosaved project loaded. '
              'မူကြမ်း ပြန်ဖွင့်ထားသည်။',
              style: TextStyle(color: scheme.onSecondaryContainer),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(onPressed: _clearDraft, child: const Text('Clear draft')),
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => setState(() => _draftRestored = false),
          ),
        ],
      ),
    );
  }

  void _selectTool(EditorTool tool) {
    setState(() {
      _tool = tool;
      _panelOpen = true;
    });
    if (tool == EditorTool.export) _refreshExportPlan();
  }

  /// CapCut-style groups: Edit / Text / Audio / AI / Export.
  /// AI opens a panel with Auto Cap / Remove / Voice sub-tabs.
  static const _toolGroups = <(String, IconData, String, List<EditorTool>)>[
    ('Edit', Icons.tune, 'Edit · ပြင်ဆင်ရန်', [EditorTool.edit]),
    (
      'Text',
      Icons.subtitles_outlined,
      'Text and captions · စာတန်းထိုး',
      [EditorTool.captions],
    ),
    ('Audio', Icons.graphic_eq, 'Audio · အသံ', [EditorTool.audio]),
    (
      'AI',
      Icons.auto_awesome_outlined,
      'AI tools · AI ကိရိယာများ',
      [EditorTool.autoCaption, EditorTool.aiRemove, EditorTool.aiVoice],
    ),
    ('Export', Icons.ios_share, 'Export · ထုတ်ယူရန်', [EditorTool.export]),
  ];

  void _selectGroup(List<EditorTool> tools) {
    _selectTool(tools.length == 1 ? tools.first : _aiTool);
  }

  Widget _bottomToolBar() {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: MmSpace.sm),
          child: Row(
            children: [
              for (final g in _toolGroups)
                Expanded(
                  child: MmToolButton(
                    icon: g.$2,
                    label: g.$1,
                    semanticsLabel: g.$3,
                    selected: g.$4.contains(_tool),
                    onTap: () => _selectGroup(g.$4),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sideRail() {
    final scheme = Theme.of(context).colorScheme;
    final short = MediaQuery.sizeOf(context).height < 560;
    return Container(
      width: short ? 64 : 88,
      color: scheme.surfaceContainerLow,
      child: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: MmSpace.sm),
            for (final g in _toolGroups)
              MmToolButton(
                icon: g.$2,
                label: short ? '' : g.$1,
                semanticsLabel: g.$3,
                selected: g.$4.contains(_tool),
                onTap: () => _selectGroup(g.$4),
              ),
            const SizedBox(height: MmSpace.sm),
          ],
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
              _sideRail(),
              const VerticalDivider(width: 1),
              Expanded(flex: 3, child: _previewArea()),
              SizedBox(
                width: MmBreakpoints.panelWidth(
                  MediaQuery.sizeOf(context).width,
                ),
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
    final height = MediaQuery.sizeOf(context).height;
    // CapCut-like: preview is the hero, timeline compact in the
    // middle, tool panel (bottom sheet) gets the remaining lower
    // section with its own scroll and can be closed / swiped down
    // to enlarge the preview. Preview share shrinks a little vs
    // v0.7 so the sheet shows more than 2 rows on small phones.
    return Column(
      children: [
        if (_panelOpen)
          SizedBox(
            height: (height * 0.40).clamp(240.0, 420.0),
            child: _previewArea(),
          )
        else
          Expanded(child: _previewArea()),
        _timeline(compact: true),
        if (_panelOpen) Expanded(child: _toolPanel(showClose: true)),
      ],
    );
  }

  // ---------- Preview ----------

  /// One clip's preview frame (decoded surface when supplied,
  /// else photo/thumbnail bytes).
  Widget _frameFor(
    Clip clip,
    double localTime, {
    CaptionCue? cue,
    Widget? videoView,
  }) {
    return FutureBuilder<Uint8List?>(
      future: _previewBytesFor(clip),
      builder: (context, snapshot) => PreviewFrame(
        clip: clip,
        localTime: localTime,
        cue: cue,
        imageBytes: snapshot.data,
        fitMode: _fitMode,
        captionStyle: _captionStyle,
        videoView: videoView,
      ),
    );
  }

  /// Preview frame for the playhead clip, blended with the
  /// outgoing clip while the playhead is inside a transition
  /// overlap (v0.3.1, see preview_transition.dart). The incoming
  /// clip keeps the decoded video surface + caption; the
  /// outgoing clip renders from its thumbnail/photo bytes.
  Widget _previewFrameStack(
    Clip? currentClip,
    double localTime,
    CaptionCue? currentCue,
    Widget? videoView,
  ) {
    if (currentClip == null) {
      return PreviewFrame(
        clip: null,
        localTime: 0,
        captionStyle: _captionStyle,
      );
    }
    final incoming = _frameFor(
      currentClip,
      localTime,
      cue: currentCue,
      videoView: videoView,
    );
    final blend = previewTransitionBlend(
      clips: _clips,
      starts: widget.core.clipStartTimes(_clips),
      transitionDurations: widget.core.transitionDurations(_clips),
      playhead: _playhead,
    );
    if (blend == null || _clips[blend.incomingIndex].id != currentClip.id) {
      return incoming;
    }
    final starts = widget.core.clipStartTimes(_clips);
    final outgoing = _clips[blend.outgoingIndex];
    final outgoingLocal = (_playhead - starts[blend.outgoingIndex])
        .clamp(0.0, outgoing.duration)
        .toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        color: Colors.black,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Stack(
              fit: StackFit.expand,
              children: [
                Transform.translate(
                  key: const Key('preview-transition-outgoing'),
                  offset: Offset(blend.outgoingOffsetX * width, 0),
                  child: _frameFor(outgoing, outgoingLocal),
                ),
                Transform.translate(
                  offset: Offset(blend.incomingOffsetX * width, 0),
                  child: Opacity(
                    key: const Key('preview-transition-incoming'),
                    opacity: blend.incomingOpacity,
                    child: incoming,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _previewArea() {
    final (:clip, :localTime) = _playheadClip();
    final currentClip = clip;
    final videoView =
        (_previewReady &&
            currentClip != null &&
            _previewClipId == currentClip.id &&
            _previewPlayer != null &&
            _previewPlayer!.isReady)
        ? _previewPlayer!.buildView(context, crop: _fitMode == FitMode.crop)
        : null;
    CaptionCue? currentCue;
    for (final cue in _cues) {
      if (cue.contains(_playhead)) currentCue = cue;
    }
    final scheme = Theme.of(context).colorScheme;
    return Theme(
      data: MmCutTheme.dark(),
      child: Container(
        color: const Color(0xFF07090C),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                // Keep caption/text inside frame clear of overlays.
                padding: const EdgeInsets.only(top: 44, bottom: 58),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: _aspect.ratio,
                    child: _previewFrameStack(
                      currentClip,
                      localTime,
                      currentCue,
                      videoView,
                    ),
                  ),
                ),
              ),
            ),
            // Aspect chips: small overlay, preview stays large.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final preset in AspectPreset.values)
                        ChoiceChip(
                          label: Text(preset.label),
                          selected: _aspect == preset,
                          // Compact phones at textScale 1.3 overflowed
                          // by 5px with the roomy padding; height
                          // stays >=48 either way.
                          labelPadding: EdgeInsets.symmetric(
                            horizontal:
                                MediaQuery.sizeOf(context).width <
                                    MmBreakpoints.compact
                                ? 2
                                : 6,
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal:
                                MediaQuery.sizeOf(context).width <
                                    MmBreakpoints.compact
                                ? 2
                                : 6,
                            vertical: 10,
                          ),
                          onSelected: (_) {
                            setState(() => _aspect = preset);
                            _recordHistory();
                            _refreshExportPlan();
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
            // Status line only when there is vertical room: in
            // landscape phones (wide but short) it overlapped the
            // play pill and preview (Smith's v0.1.33 screenshot).
            if (MediaQuery.sizeOf(context).width >= 600 &&
                MediaQuery.sizeOf(context).height >= 600)
              Positioned(
                left: 0,
                right: 0,
                bottom: 52,
                child: Text(
                  key: const Key('preview-status'),
                  '$_previewStatus · preview approximates export.',
                  style: const TextStyle(
                    color: Color(0xFFA7B0BA),
                    fontSize: 12.5,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            // Compact play controls overlay at preview bottom.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Back to start',
                        onPressed: () {
                          setState(() => _playhead = 0);
                          _syncPreviewPlayer();
                        },
                        icon: const Icon(Icons.skip_previous),
                      ),
                      FilledButton.icon(
                        onPressed: _togglePlay,
                        icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                        label: Text(_playing ? 'Pause' : 'Play'),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          '${_fmt(_playhead)} / ${_fmt(_total)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Timeline ----------
  Widget _timeline({bool compact = false}) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    // Phone: only Add / Split / Delete inline (CapCut declutter);
    // zoom + reorder move to a labelled overflow menu. Wide
    // windows keep every tool inline.
    final inlineTools = width >= MmBreakpoints.medium;
    return Container(
      padding: EdgeInsets.fromLTRB(
        width < MmBreakpoints.compact ? 10 : 16,
        compact ? 2 : 8,
        width < MmBreakpoints.compact ? 10 : 16,
        compact ? 6 : 12,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (MediaQuery.sizeOf(context).width >= 600) ...[
                const Icon(Icons.timeline, size: 18),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  'Timeline',
                  style: Theme.of(context).textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (MediaQuery.sizeOf(context).width >= 600) ...[
                const SizedBox(width: 8),
                Text(
                  '${_fmt(_total)}s',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: 'Add clip',
                enabled: !_importing,
                onSelected: (v) {
                  switch (v) {
                    case 'video':
                      _importVideo();
                    case 'photo':
                      _importPhoto();
                    case 'music':
                      _importMusic();
                    case 'demo':
                      _addDemoClip();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'video',
                    child: ListTile(
                      leading: Icon(Icons.video_library_outlined),
                      title: Text('Import video'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'photo',
                    child: ListTile(
                      leading: Icon(Icons.photo_outlined),
                      title: Text('Import photo'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'music',
                    child: ListTile(
                      leading: Icon(Icons.music_note_outlined),
                      title: Text('Import music'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'demo',
                    child: ListTile(
                      leading: Icon(Icons.add_box_outlined),
                      title: Text('Add demo clip'),
                    ),
                  ),
                ],
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add, size: 18, color: scheme.onPrimary),
                      if (width >= MmBreakpoints.compact) ...[
                        const SizedBox(width: 4),
                        Text(
                          inlineTools ? 'Add clip' : 'Add',
                          style: TextStyle(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              IconButton(
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                tooltip: 'Split at playhead',
                onPressed: _split,
                icon: const Icon(Icons.content_cut),
              ),
              if (inlineTools) ...[
                IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                  ),
                  tooltip: 'Timeline zoom out',
                  onPressed: _timelineZoom <= 0.5
                      ? null
                      : () => setState(
                          () => _timelineZoom = (_timelineZoom / 1.4).clamp(
                            0.5,
                            3,
                          ),
                        ),
                  icon: const Icon(Icons.zoom_out, size: 20),
                ),
                IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                  ),
                  tooltip: 'Timeline zoom in',
                  onPressed: _timelineZoom >= 3
                      ? null
                      : () => setState(
                          () => _timelineZoom = (_timelineZoom * 1.4).clamp(
                            0.5,
                            3,
                          ),
                        ),
                  icon: const Icon(Icons.zoom_in, size: 20),
                ),
                IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                  ),
                  tooltip: 'Move clip left',
                  onPressed: () => _moveSelected(-1),
                  icon: const Icon(Icons.arrow_back),
                ),
                IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                  ),
                  tooltip: 'Move clip right',
                  onPressed: () => _moveSelected(1),
                  icon: const Icon(Icons.arrow_forward),
                ),
              ] else
                PopupMenuButton<String>(
                  tooltip: 'More timeline tools · နောက်ထပ်',
                  icon: const Icon(Icons.more_horiz),
                  onSelected: (v) {
                    switch (v) {
                      case 'zoom-out':
                        setState(
                          () => _timelineZoom = (_timelineZoom / 1.4).clamp(
                            0.5,
                            3,
                          ),
                        );
                      case 'zoom-in':
                        setState(
                          () => _timelineZoom = (_timelineZoom * 1.4).clamp(
                            0.5,
                            3,
                          ),
                        );
                      case 'move-left':
                        _moveSelected(-1);
                      case 'move-right':
                        _moveSelected(1);
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'zoom-in',
                      child: ListTile(
                        leading: Icon(Icons.zoom_in),
                        title: Text('Zoom in · ချဲ့ရန်'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'zoom-out',
                      child: ListTile(
                        leading: Icon(Icons.zoom_out),
                        title: Text('Zoom out · ချုံ့ရန်'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'move-left',
                      child: ListTile(
                        leading: Icon(Icons.arrow_back),
                        title: Text('Move clip left · ရှေ့သို့'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'move-right',
                      child: ListTile(
                        leading: Icon(Icons.arrow_forward),
                        title: Text('Move clip right · နောက်သို့'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              IconButton(
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                tooltip: 'Delete selected clip',
                onPressed: _deleteSelected,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          if (!compact && MediaQuery.sizeOf(context).height >= 560)
            Semantics(
              label: 'Playhead position',
              value: '${_fmt(_playhead)} of ${_fmt(_total)} seconds',
              child: Slider(
                key: const Key('playhead-slider'),
                value: _playhead.clamp(0, _total == 0 ? 1 : _total).toDouble(),
                max: _total == 0 ? 1 : _total,
                onChanged: (v) {
                  setState(() => _playhead = v);
                  _syncPreviewPlayer();
                },
              ),
            ),
          // Clips keep a usable minimum width and the strip scrolls
          // horizontally instead of squeezing/overflowing with many clips.
          if (_clips.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.video_library_outlined,
                    size: 20,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Timeline is empty — tap Add clip · ဗီဒီယို ထည့်ပါ',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            )
          else if (MediaQuery.sizeOf(context).height >= 560) ...[
            _timeRuler(),
            const SizedBox(height: 2),
          ],
          if (_clips.isNotEmpty)
            SizedBox(
              height: MediaQuery.sizeOf(context).height < 560
                  ? 40
                  : (compact ? 56 : 64),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final pxPerSecond = 14.0 * _timelineZoom;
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
                  final stripWidth = desiredTotal * scale;
                  var elapsed = 0.0;
                  var playheadX = 0.0;
                  for (var i = 0; i < _clips.length; i++) {
                    final w = desired[i] * scale;
                    if (_playhead <= elapsed + _clips[i].duration) {
                      final frac = _clips[i].duration == 0
                          ? 0.0
                          : (_playhead - elapsed) / _clips[i].duration;
                      playheadX = playheadX + w * frac.clamp(0.0, 1.0);
                      break;
                    }
                    elapsed += _clips[i].duration;
                    playheadX += w;
                  }
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: stripWidth,
                      child: Stack(
                        children: [
                          Row(
                            children: [
                              for (var i = 0; i < _clips.length; i++)
                                SizedBox(
                                  width: desired[i] * scale,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    child: Semantics(
                                      button: true,
                                      selected: i == _selected,
                                      label:
                                          'Clip ${i + 1}: ${_clips[i].name}, '
                                          '${_fmt(_clips[i].duration)} seconds',
                                      child: InkWell(
                                        onTap: () =>
                                            setState(() => _selected = i),
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          height: compact ? 56 : 64,
                                          decoration: BoxDecoration(
                                            color: i == _selected
                                                ? scheme.primary
                                                : scheme.secondaryContainer,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: i == _selected
                                                  ? scheme.primary
                                                  : scheme.outlineVariant,
                                              width: i == _selected ? 2.5 : 1,
                                            ),
                                          ),
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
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
                                                            ? Icons
                                                                  .movie_outlined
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
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                    child: Text(
                                                      '${_clips[i].name} · '
                                                      '${_fmt(_clips[i].duration)}s',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.w600,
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
                          Positioned(
                            left: stripWidth <= 2
                                ? 0
                                : playheadX.clamp(0, stripWidth - 2),
                            top: 0,
                            bottom: 0,
                            child: IgnorePointer(
                              child: Container(
                                width: 2.5,
                                decoration: BoxDecoration(
                                  color: scheme.tertiary,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          if (_audioTracks.any((t) => t.beatMarkers.isNotEmpty) && _total > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Icon(
                    Icons.graphic_eq,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Beats',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final beats = <double>[
                          for (final t in _audioTracks)
                            ...timelineBeats(
                              markers: t.beatMarkers,
                              offset: t.startOffset,
                              loop: t.loop,
                              loopDuration: t.sourceDuration,
                              totalDuration: _total,
                            ),
                        ];
                        return SizedBox(
                          height: 12,
                          child: Stack(
                            children: [
                              for (final b in beats)
                                Positioned(
                                  left: (b / _total * c.maxWidth).clamp(
                                    0,
                                    c.maxWidth - 2,
                                  ),
                                  top: 1,
                                  child: Container(
                                    width: 2,
                                    height: 10,
                                    color: scheme.primary,
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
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
  Widget _timeRuler() {
    final scheme = Theme.of(context).colorScheme;
    final step = _total <= 60 ? 10.0 : (_total <= 180 ? 30.0 : 60.0);
    final marks = <double>[];
    for (var t = 0.0; t <= _total; t += step) {
      marks.add(t);
    }
    if (marks.isEmpty || marks.last != _total) marks.add(_total);
    return Row(
      children: [
        Icon(Icons.movie_outlined, size: 14, color: scheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(
          'Video',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => Stack(
              children: [
                Container(height: 14),
                for (final t in marks)
                  Positioned(
                    left: _total == 0
                        ? 0
                        : (t / _total * (c.maxWidth - 34)).clamp(
                            0,
                            c.maxWidth - 34,
                          ),
                    child: Text(
                      '${_fmt(t)}s',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _toolPanel({bool showClose = false}) {
    final scheme = Theme.of(context).colorScheme;
    final (title, subtitle) = switch (_tool) {
      EditorTool.edit => (
        'Clip editor',
        'Trim, speed, filters & text · ပြင်ဆင်ရန်',
      ),
      EditorTool.captions => (
        'Text & captions',
        'Edit timing and text · စာတန်းထိုး ပြင်ရန်',
      ),
      EditorTool.audio => ('Audio', 'Music, voiceover, beats · အသံ'),
      EditorTool.autoCaption => (
        'Auto captions (on-device)',
        'Whisper runs locally · အသံကနေ စာတန်းထိုး',
      ),
      EditorTool.aiRemove => (
        'AI background remove',
        'On-device matting · နောက်ခံ ဖယ်ရှားရန်',
      ),
      EditorTool.aiVoice => (
        'AI voice (Burmese + English)',
        'Offline Nara + Piper English voices · မြန်မာ AI အသံ',
      ),
      EditorTool.export => ('Export video', 'No watermark, ever · ထုတ်ယူရန်'),
    };
    final isAi = const [
      EditorTool.autoCaption,
      EditorTool.aiRemove,
      EditorTool.aiVoice,
    ].contains(_tool);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: showClose ? MmRadius.sheet : null,
        border: showClose
            ? Border(top: BorderSide(color: scheme.outlineVariant))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showClose)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) > 200) {
                  setState(() => _panelOpen = false);
                }
              },
              child: const MmDragHandle(),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MmSpace.lg,
              MmSpace.sm,
              MmSpace.sm,
              MmSpace.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (showClose)
                  IconButton(
                    tooltip: 'Close panel · ပိတ်ရန်',
                    onPressed: () => setState(() => _panelOpen = false),
                    icon: const Icon(Icons.keyboard_arrow_down),
                  ),
              ],
            ),
          ),
          if (isAi)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MmSpace.lg,
                0,
                MmSpace.lg,
                MmSpace.sm,
              ),
              child: Wrap(
                spacing: MmSpace.sm,
                runSpacing: MmSpace.sm,
                children: [
                  for (final (tool, label, icon) in const [
                    (
                      EditorTool.autoCaption,
                      'Auto Caption',
                      Icons.record_voice_over_outlined,
                    ),
                    (
                      EditorTool.aiRemove,
                      'AI Remove',
                      Icons.auto_fix_high_outlined,
                    ),
                    (EditorTool.aiVoice, 'AI Voice', Icons.mic_outlined),
                  ])
                    ChoiceChip(
                      avatar: Icon(icon, size: 18),
                      label: Text(label),
                      selected: _tool == tool,
                      onSelected: (_) {
                        _aiTool = tool;
                        _selectTool(tool);
                      },
                    ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 72),
              child: switch (_tool) {
                EditorTool.edit => _editPanel(),
                EditorTool.captions => _captionsPanel(),
                EditorTool.audio => _audioPanel(),
                EditorTool.autoCaption => _aiPanel(AiJobKind.autoCaption),
                EditorTool.aiRemove => _aiPanel(AiJobKind.backgroundRemove),
                EditorTool.aiVoice => _aiPanel(AiJobKind.aiVoice),
                EditorTool.export => _exportPanel(),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(IconData icon, String title, String hint) =>
      MmEmptyState(icon: icon, title: title, hint: hint);

  /// Audio tracks + bundled music, shared by Edit and Audio panels.
  Widget _audioSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(
          'Audio tracks (music / voice)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              key: const Key('voiceover-record'),
              onPressed: _voiceRecorder.isAvailable || _recordingVoice
                  ? _toggleVoiceover
                  : null,
              icon: Icon(
                _recordingVoice ? Icons.stop_circle_outlined : Icons.mic,
              ),
              label: Text(
                _recordingVoice
                    ? 'Stop · ${_fmt(_recordElapsed)}s'
                    : 'Record voiceover',
              ),
            ),
            Text(
              _recordingVoice
                  ? 'Recording at ${_fmt(_recordStartPlayhead)}s…'
                  : 'Adds a voice track at the playhead '
                        '(${_fmt(_playhead)}s).',
            ),
          ],
        ),
        Text(
          _voiceoverStatus ?? _voiceRecorder.statusLabel,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto-duck music under voice'),
          subtitle: const Text(
            'Export lowers music while voice tracks play '
            '(sidechain) and under caption cues. Preview plays '
            'music + voice with the playhead and ducks music to '
            '25% as an approximation.',
          ),
          value: _duckMusic,
          onChanged: (v) {
            setState(() => _duckMusic = v);
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        if (_previewAudioStatus != null)
          Text(
            _previewAudioStatus!,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (_audioTracks.isEmpty)
          const Text('None — import music or voice to mix over clip audio.'),
        for (var i = 0; i < _audioTracks.length; i++) ...[
          Row(
            children: [
              Icon(
                _audioTracks[i].kind == AudioTrackKind.voice
                    ? Icons.mic_outlined
                    : Icons.music_note_outlined,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${_audioTracks[i].kind.label}: ${_audioTracks[i].name}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Remove track',
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  setState(() => _audioTracks.removeAt(i));
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
            ],
          ),
          Text(
            'Volume ${(cleanVolume(_audioTracks[i].volume) * 100).round()}%'
            ' · starts at ${_fmt(_audioTracks[i].startOffset)}s',
          ),
          Slider(
            value: cleanVolume(_audioTracks[i].volume),
            min: 0,
            max: 2,
            divisions: 20,
            onChanged: (v) => setState(() => _audioTracks[i].volume = v),
            onChangeEnd: (_) {
              _recordHistory();
              _refreshExportPlan();
            },
          ),
          Slider(
            value: _audioTracks[i].startOffset.clamp(0, _total + 10),
            min: 0,
            max: _total + 10,
            onChanged: (v) => setState(() => _audioTracks[i].startOffset = v),
            onChangeEnd: (_) {
              _recordHistory();
              _refreshExportPlan();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Loop to cover timeline'),
            value: _audioTracks[i].loop,
            onChanged: (v) {
              setState(() => _audioTracks[i].loop = v);
              _recordHistory();
              _refreshExportPlan();
            },
          ),
          if (_audioTracks[i].kind == AudioTrackKind.voice)
            FutureBuilder(
              future: _thumbs.waveformFor(
                Clip(
                  id: _audioTracks[i].id,
                  name: _audioTracks[i].name,
                  sourcePath: _audioTracks[i].sourcePath,
                  sourceDuration: _audioTracks[i].sourceDuration ?? 1,
                ),
              ),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) {
                  return Text(
                    _thumbs.isAvailable
                        ? 'Waveform unavailable for this voice track.'
                        : 'Waveform needs FFmpeg (bundled on Android).',
                    style: Theme.of(context).textTheme.bodySmall,
                  );
                }
                return Image.memory(
                  bytes,
                  height: 36,
                  width: double.infinity,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                );
              },
            ),
          if (_audioTracks[i].kind == AudioTrackKind.music) ...[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  key: Key('detect-beats-${_audioTracks[i].id}'),
                  onPressed: _detectingBeats.contains(_audioTracks[i].id)
                      ? null
                      : () => _detectBeats(_audioTracks[i]),
                  icon: const Icon(Icons.graphic_eq, size: 18),
                  label: Text(
                    _detectingBeats.contains(_audioTracks[i].id)
                        ? 'Detecting…'
                        : 'Detect beats',
                  ),
                ),
                OutlinedButton.icon(
                  key: Key('snap-beat-${_audioTracks[i].id}'),
                  onPressed: _audioTracks[i].beatMarkers.isEmpty
                      ? null
                      : () => _snapSplitToBeat(_audioTracks[i]),
                  icon: const Icon(Icons.content_cut, size: 18),
                  label: const Text('Snap split to beat'),
                ),
              ],
            ),
            Text(
              _audioTracks[i].beatMarkers.isEmpty
                  ? 'No beat markers yet. ${_beatAnalyzer.statusLabel}'
                  : '${_audioTracks[i].beatMarkers.length} beat markers'
                        ' · first at '
                        '${_fmt(_audioTracks[i].beatMarkers.first)}s',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
        const SizedBox(height: 12),
        Text(
          'Bundled music (license-free loops)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const Text(
          'Procedural synth loops generated on this device — no '
          'download and no copyrighted audio, so exports can use '
          'them freely. Simple synth, not studio recordings.',
        ),
        for (final loop in bundledLoops)
          Row(
            children: [
              const Icon(Icons.library_music_outlined, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${loop.name} · ${loop.mood} · ${loop.bpm} BPM · '
                  '${loop.durationSeconds.toStringAsFixed(0)}s loop',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: _importing ? null : () => _addBundledMusic(loop),
                child: const Text('Add'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _audioPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const MmSectionHeader(
          icon: Icons.graphic_eq,
          title: 'Music & voice · အသံ',
          subtitle:
              'Record voiceover, add music, auto-duck and beat '
              'markers. Export mixes everything.',
        ),
        const SizedBox(height: MmSpace.md),
        _audioSection(),
        const SizedBox(height: MmSpace.md),
        Wrap(
          spacing: MmSpace.sm,
          runSpacing: MmSpace.sm,
          children: [
            FilledButton.icon(
              onPressed: _importing ? null : _importMusic,
              icon: const Icon(Icons.music_note_outlined),
              label: const Text('Import music'),
            ),
            OutlinedButton.icon(
              onPressed: _importing ? null : _importVoice,
              icon: const Icon(Icons.mic_outlined),
              label: const Text('Import voice'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _editPanel() {
    final clip = _selectedClip;
    if (clip == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _templateChips(),
          _emptyState(
            Icons.movie_outlined,
            'No clip yet · ကလစ် မရှိသေးပါ',
            'Import a video or photo from the timeline to start editing.',
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _templateChips(collapsed: true),
        Row(
          children: [
            Expanded(
              child: Text(
                'Selected clip',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Move clip left',
              onPressed: () => _moveSelected(-1),
              icon: const Icon(Icons.arrow_back),
            ),
            IconButton(
              tooltip: 'Move clip right',
              onPressed: () => _moveSelected(1),
              icon: const Icon(Icons.arrow_forward),
            ),
          ],
        ),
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
          onChanged: (v) {
            setState(() {
              clip.speed = v;
              _clampPlayhead();
            });
            _syncPreviewPlayer();
          },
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
          onChanged: (v) {
            setState(() => clip.volume = v);
            _syncPreviewPlayer();
          },
          onChangeEnd: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const Text('Effects · filter / transition / animation search'),
        const SizedBox(height: 6),
        TextField(
          key: const Key('effect-search'),
          decoration: const InputDecoration(
            hintText: 'Search effects… e.g. sunset, wipe, pan',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _effectQuery = v),
        ),
        const SizedBox(height: 12),
        const Text('Filter (grouped, applied on export)'),
        for (final group in ['Basic', 'Warm', 'Cool', 'Drama'])
          if (FilterPreset.values.any(
            (f) => f.group == group && _effectMatches(f.label),
          )) ...[
            const SizedBox(height: 6),
            Text(group, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final f in FilterPreset.values.where(
                  (f) => f.group == group && _effectMatches(f.label),
                ))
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
          ],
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
        const Text('Transition into this clip (preview blend + export xfade)'),
        const SizedBox(height: 6),
        if (_selected == 0)
          const Text('First clip has no transition — select a later clip.')
        else ...[
          Wrap(
            spacing: 8,
            children: [
              for (final t in TransitionType.values.where(
                (t) => _effectMatches(t.label),
              ))
                ChoiceChip(
                  label: Text(t.label),
                  selected: clip.transitionIn == t,
                  onSelected: (_) {
                    setState(() => clip.transitionIn = t);
                    _recordHistory();
                    _refreshExportPlan();
                  },
                ),
            ],
          ),
          if (clip.transitionIn != TransitionType.none) ...[
            Text(
              'Transition length: '
              '${clip.transitionDuration.toStringAsFixed(1)}s '
              '(total timeline shrinks by the overlap)',
            ),
            Slider(
              value: clip.transitionDuration.clamp(0.1, 2).toDouble(),
              min: 0.1,
              max: 2,
              divisions: 19,
              onChanged: (v) => setState(() => clip.transitionDuration = v),
              onChangeEnd: (_) {
                _recordHistory();
                _refreshExportPlan();
              },
            ),
          ],
        ],
        const SizedBox(height: 12),
        const Text('Sticker (emoji/text, burned into export)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final preset in stickerPresets)
              ChoiceChip(
                label: Text(preset),
                selected: clip.sticker == preset,
                onSelected: (v) {
                  setState(() => clip.sticker = v ? preset : '');
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('sticker-${clip.id}'),
          initialValue: clip.sticker,
          decoration: const InputDecoration(
            labelText: 'Custom sticker text',
            hintText: 'e.g. NEW!',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => clip.sticker = v,
          onFieldSubmitted: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final pos in StickerPosition.values)
              ChoiceChip(
                label: Text(pos.label),
                selected: clip.stickerPosition == pos,
                onSelected: (_) {
                  setState(() => clip.stickerPosition = pos);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const Text(
          'Emoji stickers need a colour-emoji system font in export; '
          'plain text always renders.',
        ),
        const SizedBox(height: 12),
        const Text('Text templates (sets the text overlay above)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final template in textTemplates.where(
              (t) => _effectMatches(t.label),
            ))
              ActionChip(
                label: Text(template.label),
                onPressed: () {
                  setState(() => clip.textOverlay = template.text);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        if (!clip.isImage) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Freeze frame'),
            subtitle: const Text(
              'Holds the first frame of the trim window, silent '
              '(background music can cover it).',
            ),
            value: clip.freezeFrame,
            onChanged: (v) {
              setState(() => clip.freezeFrame = v);
              _recordHistory();
              _refreshExportPlan();
            },
          ),
          if (clip.freezeFrame) ...[
            Text('Freeze length: ${clip.freezeDuration.toStringAsFixed(1)}s'),
            Slider(
              value: clip.freezeDuration.clamp(0.5, 10).toDouble(),
              min: 0.5,
              max: 10,
              divisions: 19,
              onChanged: (v) => setState(() {
                clip.freezeDuration = v;
                _clampPlayhead();
              }),
              onChangeEnd: (_) {
                _recordHistory();
                _refreshExportPlan();
              },
            ),
          ],
        ],
        const SizedBox(height: 12),
        const Text('Animation (basic keyframe preset, export zoompan)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final preset in AnimationPreset.values.where(
              (a) => _effectMatches(a.label),
            ))
              ChoiceChip(
                label: Text(preset.label),
                selected: clip.animation == preset,
                onSelected: (_) {
                  setState(() => clip.animation = preset);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const Text(
          'Zoom / pan / pulse across the whole clip (export zoompan).',
        ),
        const SizedBox(height: 12),
        const Text('Chroma key · green/blue screen (export)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final c in ChromaKeyPreset.values)
              ChoiceChip(
                key: Key('chroma-${c.name}'),
                label: Text(c.label),
                selected: clip.chromaKey == c,
                onSelected: (_) {
                  setState(() => clip.chromaKey = c);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        if (clip.chromaKey != ChromaKeyPreset.none) ...[
          Text(
            'Key strength: '
            '${clip.chromaSimilarity.toStringAsFixed(2)}',
          ),
          Slider(
            value: clip.chromaSimilarity,
            min: 0.05,
            max: 0.6,
            divisions: 11,
            onChanged: (v) => setState(() => clip.chromaSimilarity = v),
            onChangeEnd: (_) {
              _recordHistory();
              _refreshExportPlan();
            },
          ),
          const Text(
            'Preview shows a badge; keying renders in export. '
            'Even lighting gives the cleanest edge.',
          ),
        ],
        const SizedBox(height: 12),
        const Text('Mask shape (export + preview)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final m in MaskShape.values)
              ChoiceChip(
                key: Key('mask-${m.name}'),
                label: Text(m.label),
                selected: clip.maskShape == m,
                onSelected: (_) {
                  setState(() => clip.maskShape = m);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Background for chroma/mask (image or video)'),
        const SizedBox(height: 6),
        TextFormField(
          key: ValueKey('background-${clip.id}-$_pathFieldEpoch'),
          initialValue: clip.backgroundPath,
          decoration: const InputDecoration(
            labelText: 'Background media path',
            hintText: 'Empty = black behind chroma/mask',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => clip.backgroundPath = v,
          onFieldSubmitted: (_) {
            setState(() => clip.backgroundPath = clip.backgroundPath.trim());
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('background-pick-photo'),
              onPressed: _importing
                  ? null
                  : () => _pickBackground(clip, photo: true),
              icon: const Icon(Icons.image_outlined),
              label: const Text('Pick photo'),
            ),
            OutlinedButton.icon(
              key: const Key('background-pick-video'),
              onPressed: _importing
                  ? null
                  : () => _pickBackground(clip, photo: false),
              icon: const Icon(Icons.movie_outlined),
              label: const Text('Pick video'),
            ),
            if (clip.backgroundPath.trim().isNotEmpty)
              OutlinedButton.icon(
                key: const Key('background-clear'),
                onPressed: () {
                  setState(() {
                    clip.backgroundPath = '';
                    _pathFieldEpoch++;
                  });
                  _recordHistory();
                  _refreshExportPlan();
                },
                icon: const Icon(Icons.clear),
                label: const Text('Clear'),
              ),
          ],
        ),
        const Text(
          'With chroma key or a mask on, export composites this '
          'clip over the background (scaled/cropped to the frame; '
          'video loops, its audio is not used). Preview shows a '
          'badge only — compositing is export-only. Without '
          'chroma/mask the background is ignored.',
        ),
        const SizedBox(height: 12),
        const Text('Keyframes (scale / position / opacity)'),
        const Text(
          'Add 2+ points; values interpolate with easing in preview '
          'and export. Move the playhead into this clip, add a '
          'point, then adjust it below.',
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              key: const Key('keyframe-add'),
              label: const Text('Add at playhead'),
              onPressed: () {
                final starts = widget.core.clipStartTimes(_clips);
                final index = _clips.indexOf(clip);
                final local = index < 0
                    ? 0.0
                    : (_playhead - starts[index])
                          .clamp(0.0, clip.duration)
                          .toDouble();
                final at = keyframeAt(clip.keyframes, local);
                setState(() {
                  clip.keyframes = sortedKeyframes([
                    ...clip.keyframes,
                    Keyframe(
                      time: local,
                      scale: at.scale,
                      offsetX: at.offsetX,
                      offsetY: at.offsetY,
                      opacity: at.opacity,
                    ),
                  ]);
                  _selectedKeyframe = clip.keyframes.indexWhere(
                    (k) => (k.time - local).abs() < 0.001,
                  );
                });
                _recordHistory();
                _refreshExportPlan();
              },
            ),
            if (clip.keyframes.isNotEmpty)
              ActionChip(
                key: const Key('keyframe-clear'),
                label: const Text('Clear keyframes'),
                onPressed: () {
                  setState(() {
                    clip.keyframes = [];
                    _selectedKeyframe = 0;
                  });
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        if (clip.keyframes.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < clip.keyframes.length; i++)
                ChoiceChip(
                  key: Key('keyframe-chip-$i'),
                  label: Text('${clip.keyframes[i].time.toStringAsFixed(1)}s'),
                  selected: _selectedKeyframe == i,
                  onSelected: (_) => setState(() => _selectedKeyframe = i),
                ),
            ],
          ),
          Builder(
            builder: (context) {
              final i = _selectedKeyframe.clamp(0, clip.keyframes.length - 1);
              final kf = clip.keyframes[i];
              Widget slider(
                String label,
                double value,
                double min,
                double max,
                void Function(double) apply,
              ) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$label: ${value.toStringAsFixed(2)}'),
                  Slider(
                    value: value.clamp(min, max).toDouble(),
                    min: min,
                    max: max,
                    onChanged: (v) => setState(() => apply(v)),
                    onChangeEnd: (_) {
                      _recordHistory();
                      _refreshExportPlan();
                    },
                  ),
                ],
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  slider(
                    'Scale',
                    kf.scale,
                    0.25,
                    3,
                    (v) => kf.scale = cleanKeyframeScale(v),
                  ),
                  slider(
                    'Position X',
                    kf.offsetX,
                    -1,
                    1,
                    (v) => kf.offsetX = cleanKeyframeOffset(v),
                  ),
                  slider(
                    'Position Y',
                    kf.offsetY,
                    -1,
                    1,
                    (v) => kf.offsetY = cleanKeyframeOffset(v),
                  ),
                  slider(
                    'Opacity',
                    kf.opacity,
                    0,
                    1,
                    (v) => kf.opacity = cleanKeyframeOpacity(v),
                  ),
                  const Text('Easing to next point'),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final e in KeyframeEasing.values)
                        ChoiceChip(
                          key: Key('easing-${e.name}'),
                          label: Text(e.label),
                          selected: kf.easing == e,
                          onSelected: (_) {
                            setState(() => kf.easing = e);
                            _recordHistory();
                            _refreshExportPlan();
                          },
                        ),
                    ],
                  ),
                  TextButton.icon(
                    key: const Key('keyframe-delete'),
                    icon: const Icon(Icons.delete_outline),
                    label: Text(
                      'Delete keyframe at '
                      '${kf.time.toStringAsFixed(1)}s',
                    ),
                    onPressed: () {
                      setState(() {
                        clip.keyframes.removeAt(i);
                        _selectedKeyframe = 0;
                      });
                      _recordHistory();
                      _refreshExportPlan();
                    },
                  ),
                ],
              );
            },
          ),
        ],
        if (!clip.isImage && !clip.isFrozen)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Noise reduction'),
            subtitle: const Text(
              'FFT denoise (afftdn) on this clip\'s audio in export. '
              'Preview has no audio playback, so it shows as a badge.',
            ),
            value: clip.noiseReduction,
            onChanged: (v) {
              setState(() => clip.noiseReduction = v);
              _recordHistory();
              _refreshExportPlan();
            },
          ),
        if (!clip.isImage && !clip.isFrozen) _silenceCutSection(clip),
        _audioSection(),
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
            FilledButton.icon(
              onPressed: _importing ? null : _importVoice,
              icon: const Icon(Icons.mic_outlined),
              label: const Text('Import voice'),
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

  // ---------- Silence auto-cut ----------
  Widget _silenceCutSection(Clip clip) {
    final suggestion = _silenceSuggestion;
    final showSuggestion = suggestion != null && suggestion.clipId == clip.id;
    final canDetect =
        _silenceDetector.isAvailable &&
        !clip.isDemo &&
        clip.hasAudio &&
        !_detectingSilence;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text('Silence auto-cut', style: Theme.of(context).textTheme.titleSmall),
        const Text(
          'Finds silent parts with FFmpeg silencedetect '
          '(threshold -35 dB — quiet speech below it counts as '
          'silence) and suggests removing them. Nothing changes '
          'until you tap Apply; undo restores the clip.',
        ),
        Text('Minimum silence: ${_silenceMinDuration.toStringAsFixed(1)}s'),
        Slider(
          value: _silenceMinDuration,
          min: 0.3,
          max: 2,
          divisions: 17,
          onChanged: (v) => setState(() => _silenceMinDuration = v),
        ),
        if (!_silenceDetector.isAvailable)
          Text(_silenceDetector.statusLabel)
        else if (clip.isDemo)
          const Text('Demo clips have no audio file to analyse.')
        else if (!clip.hasAudio)
          const Text('This clip has no audio stream to analyse.'),
        const SizedBox(height: 6),
        FilledButton.icon(
          onPressed: canDetect ? () => _detectSilence(clip) : null,
          icon: const Icon(Icons.content_cut_outlined),
          label: Text(_detectingSilence ? 'Detecting…' : 'Detect silence'),
        ),
        if (_silenceStatus != null) ...[
          const SizedBox(height: 6),
          Text(_silenceStatus!),
        ],
        if (showSuggestion) ...[
          const SizedBox(height: 6),
          Text(
            'Suggestion: keep ${suggestion.result.clips.length} '
            'part(s), remove ${suggestion.result.removedParts} '
            'silent part(s) '
            '(~${_fmt(suggestion.result.removedSeconds)}s).',
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _applySilenceSuggestion(clip),
                icon: const Icon(Icons.check),
                label: const Text('Apply silence cut'),
              ),
              OutlinedButton(
                onPressed: () => setState(() {
                  _silenceSuggestion = null;
                  _silenceStatus = 'Suggestion dismissed — clip unchanged.';
                }),
                child: const Text('Dismiss'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _detectSilence(Clip clip) async {
    setState(() {
      _detectingSilence = true;
      _silenceStatus = 'Running FFmpeg silencedetect…';
      _silenceSuggestion = null;
    });
    try {
      final ranges = await _silenceDetector.detect(
        clip,
        minDuration: _silenceMinDuration,
      );
      if (!mounted) return;
      final result = applySilenceCut(
        clip,
        ranges,
        existingIds: _clips.map((c) => c.id).toSet(),
      );
      setState(() {
        _detectingSilence = false;
        if (!result.changed) {
          _silenceStatus = ranges.isEmpty
              ? 'No silence of ${_silenceMinDuration.toStringAsFixed(1)}s '
                    'or longer found at -35 dB. Clip unchanged.'
              : 'Silence found, but removing it would leave nothing '
                    'usable (or only the padding). Clip unchanged.';
        } else {
          _silenceSuggestion = (clipId: clip.id, result: result);
          _silenceStatus =
              'Found ${ranges.length} silent range(s). Review the '
              'suggestion below — nothing is cut yet.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _detectingSilence = false;
        _silenceStatus = 'Silence detection failed: $error';
      });
    }
  }

  void _applySilenceSuggestion(Clip clip) {
    final suggestion = _silenceSuggestion;
    if (suggestion == null || suggestion.clipId != clip.id) return;
    final index = _clips.indexWhere((c) => c.id == clip.id);
    if (index < 0) return;
    setState(() {
      _clips.replaceRange(index, index + 1, suggestion.result.clips);
      _selected = index;
      _silenceSuggestion = null;
      _silenceStatus =
          'Silence cut applied: ${suggestion.result.clips.length} '
          'clip(s), ~${_fmt(suggestion.result.removedSeconds)}s '
          'removed. Undo restores the original.';
      _clampPlayhead();
    });
    _recordHistory();
    _refreshExportPlan();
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
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('srt-import'),
              onPressed: _importSrtDialog,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('Import SRT (paste)'),
            ),
          ],
        ),
        if (_captionImportStatus != null) ...[
          const SizedBox(height: 6),
          Text(_captionImportStatus!),
        ],
        const SizedBox(height: 8),
        if (_cues.isEmpty)
          _emptyState(
            Icons.subtitles_outlined,
            'No captions yet · စာတန်းထိုး မရှိသေးပါ',
            'Add a cue, or generate them on-device with Auto Caption.',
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
                    tooltip: 'Edit cue',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _editCue(cue),
                  ),
                  IconButton(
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
        const Text('Caption style (preview + burn-in)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final style in CaptionStylePreset.values)
              ChoiceChip(
                label: Text(style.label),
                selected: _captionStyle == style,
                onSelected: (_) {
                  setState(() => _captionStyle = style);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const Text(
          'Size / colour / position preset. Burn-in uses the same '
          'style in the subtitles filter (system font).',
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

  /// Paste-import SRT cues: parse with the core [parseSrt]
  /// (BOM/CRLF/optional numbering/tags handled there), then append
  /// or replace. Invalid/empty paste shows an error in the dialog
  /// and imports nothing — never fake cues.
  Future<void> _importSrtDialog() async {
    final controller = TextEditingController();
    String? error;
    final mode = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Import SRT (paste)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Paste SubRip (.srt) text. Cues keep their SRT '
                  'times; tags are stripped.',
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('srt-import-field'),
                  controller: controller,
                  minLines: 6,
                  maxLines: 12,
                  decoration: const InputDecoration(
                    hintText: '1\n00:00:00,000 --> 00:00:02,000\nHello',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              key: const Key('srt-import-replace'),
              onPressed: () {
                if (parseSrt(controller.text).isEmpty) {
                  setLocal(
                    () => error =
                        'No valid SRT cues found — check the '
                        'timing lines (00:00:00,000 --> 00:00:02,000). '
                        'Nothing imported.',
                  );
                  return;
                }
                Navigator.pop(context, 'replace');
              },
              child: const Text('Replace'),
            ),
            FilledButton(
              key: const Key('srt-import-append'),
              onPressed: () {
                if (parseSrt(controller.text).isEmpty) {
                  setLocal(
                    () => error =
                        'No valid SRT cues found — check the '
                        'timing lines (00:00:00,000 --> 00:00:02,000). '
                        'Nothing imported.',
                  );
                  return;
                }
                Navigator.pop(context, 'append');
              },
              child: const Text('Append'),
            ),
          ],
        ),
      ),
    );
    final imported = parseSrt(controller.text);
    // The dialog future completes when popping starts; disposing
    // now would break the exit animation still building the field.
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    if (mode == null || imported.isEmpty || !mounted) return;
    setState(() {
      // Fresh unique ids so appended cues never collide.
      final fresh = [
        for (final cue in imported)
          CaptionCue(
            id: 'cue-${++_cueCounter}',
            start: cue.start,
            end: cue.end,
            text: cue.text,
          ),
      ];
      if (mode == 'replace') _cues.clear();
      _cues.addAll(fresh);
      _cues.sort((a, b) => a.start.compareTo(b.start));
      _captionImportStatus =
          'Imported ${fresh.length} SRT cues '
          '(${mode == 'replace' ? 'replaced' : 'appended'}). '
          'Total ${_cues.length} cues.';
    });
    _recordHistory();
    _refreshSrt();
    _refreshExportPlan();
    _snack(_captionImportStatus!);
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
        // Panel header + sub-tabs already name this tool; go
        // straight to honest model status (no duplicate title).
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
    final blocker = _captionJob.blocker(
      models: _models,
      clips: _clips,
      modelId: _captionModelId,
    );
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
        Wrap(
          spacing: 8,
          children: [
            for (final spec in _models.catalogFor(AiJobKind.autoCaption))
              ChoiceChip(
                label: Text(spec.displayName),
                selected: _captionModelId == spec.id,
                onSelected: _captioning
                    ? null
                    : (_) => setState(() => _captionModelId = spec.id),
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
                  'on-device. freecoco is recommended for Burmese '
                  '(best on real human speech); Whisper for English. '
                  'Captions still need review.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _runAutoCaption() async {
    final blocker = _captionJob.blocker(
      models: _models,
      clips: _clips,
      modelId: _captionModelId,
    );
    if (blocker != null) {
      _snack(blocker);
      return;
    }
    setState(() {
      _captioning = true;
      _captionStatus = 'Extracting audio…';
    });
    try {
      final modelPath = await _models.installedPathOf(_captionModelId);
      if (modelPath == null) {
        throw StateError('Whisper model file missing from cache.');
      }
      final cues = await _captionJob.run(
        clips: List.of(_clips),
        modelPath: modelPath,
        language: _captionLanguage,
        modelId: _captionModelId,
        vocabPath: _captionModelId == freecocoModelId
            ? await _models.installedPathOf(freecocoVocabId)
            : null,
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
          'Generate voice (offline Burmese + English TTS)',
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
        Row(
          children: [
            const SizedBox(width: 64, child: Text('Speed')),
            Expanded(
              child: Slider(
                key: const Key('voice-speed-slider'),
                value: _voiceSpeed,
                min: 0.5,
                max: 2.0,
                divisions: 30,
                label: '${_voiceSpeed.toStringAsFixed(2)}x',
                onChanged: _synthesizing
                    ? null
                    : (v) => setState(() => _voiceSpeed = v),
              ),
            ),
            SizedBox(
              width: 52,
              child: Text('${_voiceSpeed.toStringAsFixed(2)}x'),
            ),
          ],
        ),
        Row(
          children: [
            const SizedBox(width: 64, child: Text('Pitch')),
            Expanded(
              child: Slider(
                key: const Key('voice-pitch-slider'),
                value: _voicePitch,
                min: -6,
                max: 6,
                divisions: 12,
                label:
                    '${_voicePitch >= 0 ? '+' : ''}'
                    '${_voicePitch.toStringAsFixed(0)} st',
                onChanged: _synthesizing
                    ? null
                    : (v) => setState(() => _voicePitch = v),
              ),
            ),
            SizedBox(
              width: 52,
              child: Text(
                '${_voicePitch >= 0 ? '+' : ''}'
                '${_voicePitch.toStringAsFixed(0)} st',
              ),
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
              'Ready: speech is synthesized on-device (Nara Burmese / '
                  'Piper English LJ, offline) and added as a voice clip.',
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
      final wavPath = appSupportDir != null
          ? '$appSupportDir/mm-cut-voice-$_voiceCounter.wav'
          : 'mm-cut-voice-$_voiceCounter.wav';
      String? configPath;
      String? dictPath;
      if (_voice.isEnglish) {
        configPath = await _models.installedPathOf('piper-en-config');
        dictPath = await _models.installedPathOf('cmudict-en');
        if (configPath == null || dictPath == null) {
          throw StateError(
            'English voice config/dictionary missing from cache.',
          );
        }
      }
      await _tts.synthesize(
        modelPath: modelPath,
        voiceId: _voice.id,
        text: _voiceText.text,
        outputWavPath: wavPath,
        configPath: configPath,
        dictPath: dictPath,
        onProgress: (stage) {
          if (mounted) setState(() => _voiceStatus = stage);
        },
      );
      // Speed/pitch post-processing via FFmpeg core filters. Honest
      // fallback: if FFmpeg is unavailable or fails, the original
      // synthesized WAV is added and the status says so — the FX is
      // never silently claimed.
      var clipPath = wavPath;
      var fxNote = '';
      final fx = VoiceFx(
        speed: _voiceSpeed,
        pitchSemitones: _voicePitch,
        sampleRate: _voice.sampleRate,
      );
      if (!fx.isDefault) {
        if (!_exportExecutor.isAvailable) {
          fxNote =
              ' Speed/pitch not applied: FFmpeg unavailable in this '
              'build, added at normal speed/pitch.';
        } else {
          final fxPath = wavPath.replaceAll('.wav', '-fx.wav');
          var ok = false;
          await for (final progress in _exportExecutor.run(
            voiceFxArgs(inputWavPath: wavPath, outputWavPath: fxPath, fx: fx),
          )) {
            if (progress.state == ExportState.completed) ok = true;
          }
          if (ok) {
            clipPath = fxPath;
            fxNote = ' (${fx.label})';
          } else {
            fxNote =
                ' Speed/pitch failed in FFmpeg, added at normal '
                'speed/pitch.';
          }
        }
      }
      // Real duration only: probe the final WAV, never guess.
      final probed = await _mediaProbe.probeDurationSeconds(
        MediaSource(path: clipPath),
      );
      final clip = voiceClipFromWav(
        id: 'voice-$_voiceCounter',
        wavPath: clipPath,
        durationSeconds: probed,
        voiceLabel: _voice.label,
      );
      if (!mounted) return;
      setState(() {
        _clips.add(clip);
        _voiceStatus =
            'Voice clip added (${clip.duration.toStringAsFixed(1)}s, '
            '${_voice.label})$fxNote.';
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
      _snack(friendlyModelInstallError(error), error: true);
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
      final karaoke =
          _captionStyle == CaptionStylePreset.karaoke ||
          _cues.any((c) => c.words.isNotEmpty);
      burnInSrtPath = await writeTempTextFile(
        karaoke ? 'mm-cut-captions.ass' : 'mm-cut-captions.srt',
        karaoke
            ? widget.core.captionsToAss(_cues, _captionStyle)
            : widget.core.captionsToSrt(_cues),
      );
      if (burnInSrtPath == null) {
        _snack(
          'Caption burn-in needs the native app (web cannot write the '
          'SRT file or run FFmpeg). Nothing was exported.',
        );
        return;
      }
    }
    // Timestamped name: repeated exports never overwrite the
    // previous video (gallery copies stay distinct too).
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final fileName =
        'mm-cut-${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}${two(now.second)}.mp4';
    final exportPath = appExportDir != null
        ? '$appExportDir/$fileName'
        : fileName;
    final plan = await _gateway.exportPlan(
      _clips,
      _settings,
      exportPath,
      burnInSrtPath: burnInSrtPath,
    );
    if (!mounted) return;
    setState(() {
      _exporting = true;
      _exportFraction = null;
      _exportStatus = 'Starting FFmpeg…';
      _lastExportPath = null;
      _galleryLocation = null;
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
        if (progress.state == ExportState.completed &&
            progress.outputPath != null) {
          setState(() => _lastExportPath = progress.outputPath);
          await _saveExportToGallery(progress.outputPath!, auto: true);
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

  /// Save the finished export into the phone gallery (Android
  /// MediaStore Movies/Mm Cut). Automatic after export; the
  /// panel button retries manually. Desktop/web: no gallery, the
  /// file path is shown instead — never claimed as saved.
  Future<void> _saveExportToGallery(String path, {bool auto = false}) async {
    if (!_exportOutput.canSaveToGallery) {
      if (!auto) _snack('Gallery save is Android-only. File: $path');
      return;
    }
    try {
      final location = await _exportOutput.saveToGallery(path);
      if (!mounted) return;
      if (location != null) {
        setState(() => _galleryLocation = location);
        _snack('Saved to gallery: $location');
      } else if (!auto) {
        _snack('Gallery save is not available. File: $path');
      }
    } catch (error) {
      if (mounted) {
        _snack('Gallery save failed: $error\nFile kept at: $path', error: true);
      }
    }
  }

  Future<void> _shareExport() async {
    final path = _lastExportPath;
    if (path == null) return;
    try {
      final ok = await _exportOutput.shareFile(path);
      if (!ok && mounted) {
        _snack('Share sheet is not available here. File: $path');
      }
    } catch (error) {
      if (mounted) _snack('Share failed: $error', error: true);
    }
  }

  Future<void> _openExportFolder() async {
    final path = _lastExportPath;
    if (path == null) return;
    final ok = await _exportOutput.openContainingFolder(path);
    if (!ok && mounted) _snack('Exported file: $path');
  }

  Widget _exportPanel() {
    final settings = _settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MmSummaryCard(
          icon: Icons.ios_share,
          title:
              '${_aspect.label} · ${settings.width}×${settings.height} '
              '· ${settings.fps} fps',
          body:
              '~${(settings.videoBitrateKbps / 1000).toStringAsFixed(1)} '
              'Mbps · No watermark, ever · '
              '${_fmt(_total)}s timeline. '
              'ထုတ်ယူရန် အဆင်သင့်။',
          action: FilledButton.icon(
            onPressed: _exporting ? null : _runExport,
            icon: const Icon(Icons.ios_share),
            label: Text(_exporting ? 'Exporting…' : 'Export video'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
          ),
        ),
        const SizedBox(height: MmSpace.lg),
        const Text('Presets — one tap · အဆင်သင့် ပုံစံ'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in ExportPreset.values)
              ChoiceChip(
                label: Text('${preset.label} ${preset.aspect.label}'),
                selected:
                    _aspect == preset.aspect &&
                    _exportHeight == preset.exportHeight,
                onSelected: (_) {
                  setState(() {
                    _aspect = preset.aspect;
                    _exportHeight = preset.exportHeight;
                  });
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Resolution (actual frame size)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final h in [720, 1080, 1920, 2160])
              ChoiceChip(
                key: Key('export-height-$h'),
                label: Text(() {
                  final tier = settingsFor(_aspect, h, fps: _exportFps);
                  return '${tier.width}×${tier.height}';
                }()),
                selected: _exportHeight == h,
                onSelected: (_) {
                  setState(() => _exportHeight = h);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        const Text(
          '2160 is the 4K-height tier (3840×2160 at 16:9). Labels '
          'show the real frame size for the chosen aspect; bitrate '
          'auto-scales with size × fps.',
        ),
        const SizedBox(height: 12),
        const Text('Frame rate'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in exportFpsChoices)
              ChoiceChip(
                key: Key('export-fps-$f'),
                label: Text('$f fps'),
                selected: _exportFps == f,
                onSelected: (_) {
                  setState(() => _exportFps = f);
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
        const Text('Audio EQ (final mix, export)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final eq in AudioEqPreset.values)
              ChoiceChip(
                key: Key('export-eq-${eq.name}'),
                label: Text(eq.label),
                selected: _audioEq == eq,
                onSelected: (_) {
                  setState(() => _audioEq = eq);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        SwitchListTile(
          key: const Key('export-loudnorm'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Normalize loudness'),
          subtitle: const Text(
            'Single-pass loudnorm to -14 LUFS / -1.5 dBTP in '
            'export (approximation of two-pass measured loudnorm).',
          ),
          value: _loudnorm,
          onChanged: (v) {
            setState(() => _loudnorm = v);
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const SizedBox(height: 12),
        const Text('Picture-in-picture overlay (export)'),
        const SizedBox(height: 6),
        TextFormField(
          key: ValueKey('overlay-path-$_pathFieldEpoch'),
          initialValue: _overlayPath,
          decoration: const InputDecoration(
            labelText: 'Overlay image/video path',
            hintText: 'Empty = no overlay',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => _overlayPath = v,
          onFieldSubmitted: (_) {
            setState(() => _overlayPath = _overlayPath.trim());
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('overlay-pick-photo'),
              onPressed: _importing ? null : () => _pickOverlay(photo: true),
              icon: const Icon(Icons.image_outlined),
              label: const Text('Pick photo'),
            ),
            OutlinedButton.icon(
              key: const Key('overlay-pick-video'),
              onPressed: _importing ? null : () => _pickOverlay(photo: false),
              icon: const Icon(Icons.movie_outlined),
              label: const Text('Pick video'),
            ),
            if (_overlayPath.trim().isNotEmpty)
              OutlinedButton.icon(
                key: const Key('overlay-clear'),
                onPressed: () {
                  setState(() {
                    _overlayPath = '';
                    _pathFieldEpoch++;
                  });
                  _recordHistory();
                  _refreshExportPlan();
                },
                icon: const Icon(Icons.clear),
                label: const Text('Clear'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final pos in OverlayPosition.values)
              ChoiceChip(
                key: Key('overlay-pos-${pos.name}'),
                label: Text(pos.label),
                selected: _overlayPosition == pos,
                onSelected: (_) {
                  setState(() => _overlayPosition = pos);
                  _recordHistory();
                  _refreshExportPlan();
                },
              ),
          ],
        ),
        Text('Overlay size: ${(_overlayScale * 100).round()}% of frame width'),
        Slider(
          key: const Key('overlay-scale-slider'),
          value: cleanOverlayScale(_overlayScale),
          min: 0.15,
          max: 0.5,
          divisions: 35,
          onChanged: (v) => setState(() => _overlayScale = v),
          onChangeEnd: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        Text('Overlay start: ${_fmt(_overlayStart)}s'),
        Slider(
          key: const Key('overlay-start-slider'),
          value: _overlayStart.clamp(0, _total > 0 ? _total : 1).toDouble(),
          max: _total > 0 ? _total : 1,
          onChanged: (v) => setState(() => _overlayStart = v),
          onChangeEnd: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        Text(
          _overlayDuration <= 0
              ? 'Overlay length: to end'
              : 'Overlay length: ${_fmt(_overlayDuration)}s',
        ),
        Slider(
          key: const Key('overlay-duration-slider'),
          value: _overlayDuration.clamp(0, _total > 0 ? _total : 1).toDouble(),
          max: _total > 0 ? _total : 1,
          onChanged: (v) => setState(() => _overlayDuration = v < 0.05 ? 0 : v),
          onChangeEnd: (_) {
            _recordHistory();
            _refreshExportPlan();
          },
        ),
        const Text(
          'Image loops; video loops and plays from its start '
          'inside the window. Overlay audio is not mixed and '
          'preview does not show PIP — export renders it.',
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Burn captions into video'),
          subtitle: Text(
            _cues.isEmpty
                ? 'No caption cues yet — add or generate captions first.'
                : '${_cues.length} cues burned in with the subtitles '
                      'filter, ${_captionStyle.label} style (system '
                      'font; Burmese glyphs depend on installed fonts).',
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
        ExpansionTile(
          leading: const Icon(Icons.terminal_outlined),
          title: const Text('Export plan (FFmpeg, generated by the core)'),
          subtitle: const Text('Advanced · ffmpeg command · အဆင့်မြင့်'),
          children: [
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
          ],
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
        if (_lastExportPath != null) ...[
          const SizedBox(height: 12),
          SelectableText(
            _galleryLocation != null
                ? 'Saved to gallery: $_galleryLocation'
                : 'Exported: $_lastExportPath',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _shareExport,
                icon: const Icon(Icons.share),
                label: const Text('Share'),
              ),
              if (_exportOutput.canSaveToGallery && _galleryLocation == null)
                OutlinedButton.icon(
                  onPressed: () => _saveExportToGallery(_lastExportPath!),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Save to gallery'),
                ),
              OutlinedButton.icon(
                onPressed: _openExportFolder,
                icon: const Icon(Icons.folder_open_outlined),
                label: const Text('Open folder'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
