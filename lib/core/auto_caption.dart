import 'dart:convert';

import 'export_executor.dart';
import 'model_manager.dart';
import 'models.dart';

/// Auto-caption groundwork: on-device Whisper, no API.
///
/// Pipeline (all local): timeline clips → FFmpeg extracts 16 kHz mono
/// WAV → a local whisper.cpp runner transcribes with the installed
/// ggml model → cues land in the caption editor, fully editable.
///
/// Honesty rules, same as the rest of Mm Cut:
/// - The job refuses when the model is not installed or no whisper
///   runner is available, with the exact reason. It never fabricates
///   cues.
/// - Stock Whisper Burmese smoke-tested unusable (2026-12-15);
///   the Burmese fine-tunes are the Burmese picks (base q5 default,
///   small q5 quality). Captions still need review — human-speech
///   quality is untested.
enum CaptionLanguage {
  auto('auto', 'Auto-detect'),
  burmese('my', 'Burmese (မြန်မာ)'),
  english('en', 'English');

  const CaptionLanguage(this.code, this.label);

  /// whisper.cpp `-l` language code.
  final String code;
  final String label;
}

/// FFmpeg argument list that extracts the timeline audio as the
/// 16 kHz mono PCM WAV whisper.cpp expects.
///
/// Each clip contributes its trimmed window (`atrim` + `asetpts`),
/// clips are concatenated in timeline order, then resampled. Demo
/// clips (`demo://`) have no real file and are rejected by the caller
/// before this plan is built.
List<String> audioExtractionPlan(List<Clip> clips, String outputWavPath) {
  if (clips.isEmpty) {
    throw ArgumentError('Auto caption needs at least one clip.');
  }
  final args = <String>['-y'];
  for (final clip in clips) {
    args.addAll(['-i', clip.sourcePath]);
  }
  final filters = <String>[];
  for (var i = 0; i < clips.length; i++) {
    final c = clips[i];
    filters.add(
      '[$i:a]atrim=start=${_num(c.trimStart)}:end=${_num(c.trimEnd)},'
      'asetpts=PTS-STARTPTS,aresample=16000,aformat=sample_fmts=s16:'
      'channel_layouts=mono[a$i]',
    );
  }
  final labels = [for (var i = 0; i < clips.length; i++) '[a$i]'].join();
  filters.add('${labels}concat=n=${clips.length}:v=0:a=1[aout]');
  args.addAll([
    '-filter_complex',
    filters.join(';'),
    '-map',
    '[aout]',
    '-ac',
    '1',
    '-ar',
    '16000',
    '-c:a',
    'pcm_s16le',
    outputWavPath,
  ]);
  return args;
}

String _num(double v) {
  if (!v.isFinite || v < 0) return '0';
  return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

/// whisper.cpp CLI argument list: JSON output (`-oj`) so segment
/// offsets come back as data, not scraped terminal text.
List<String> whisperArgs({
  required String modelPath,
  required String wavPath,
  required String outputBasePath,
  required CaptionLanguage language,
}) {
  return [
    '-m',
    modelPath,
    '-f',
    wavPath,
    '-l',
    language.code,
    '-ojf', // full JSON: includes per-token offsets for karaoke
    '-of',
    outputBasePath,
    '-np', // no prints: progress/results stay machine-readable
  ];
}

/// Clean ASR caption text: collapse whitespace, remove space
/// before Burmese/Latin punctuation (၊ ။ . , ! ?), ensure a
/// space after ၊/။ when more text follows, drop duplicated
/// terminal punctuation, and break long cues (>42 chars) at the
/// nearest ၊/space into two lines. Never invents words.
String cleanCaptionText(String raw) {
  var s = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceAllMapped(RegExp(r'\s+([၊။.,!?;:])'), (m) => m.group(1)!);
  s = s.replaceAllMapped(RegExp(r'([၊။])(?=[^\s၊။])'), (m) => '${m.group(1)} ');
  s = s.replaceAll(RegExp(r'([။.!?])\1+'), r'$1');
  if (s.length > 42 && !s.contains('\n')) {
    final mid = s.length ~/ 2;
    var cut = s.lastIndexOf('၊ ', mid + 12);
    if (cut < 8) cut = s.lastIndexOf(' ', mid + 12);
    if (cut >= 8 && cut < s.length - 8) {
      s =
          '${s.substring(0, cut + 1).trim()}\n'
          '${s.substring(cut + 1).trim()}';
    }
  }
  return s;
}

/// Parse whisper.cpp `-oj` JSON into caption cues.
///
/// Real format (verified against whisper.cpp output):
/// `{"transcription":[{"offsets":{"from":0,"to":2400},"text":" ..."}]}`
/// with offsets in milliseconds. Empty/whitespace segments are dropped;
/// text is trimmed. Malformed input throws [FormatException] — a broken
/// transcript must surface as an error, never as invented cues.
List<CaptionCue> parseWhisperJson(String jsonText, {String idPrefix = 'auto'}) {
  final decoded = jsonDecode(jsonText);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Whisper output is not a JSON object.');
  }
  final segments = decoded['transcription'];
  if (segments is! List) {
    throw const FormatException('Whisper output has no transcription list.');
  }
  final cues = <CaptionCue>[];
  for (final segment in segments) {
    if (segment is! Map<String, dynamic>) continue;
    final text = (segment['text'] as String? ?? '').trim();
    if (text.isEmpty) continue;
    final offsets = segment['offsets'];
    if (offsets is! Map<String, dynamic>) continue;
    final fromMs = (offsets['from'] as num?)?.toDouble();
    final toMs = (offsets['to'] as num?)?.toDouble();
    if (fromMs == null || toMs == null || toMs <= fromMs) continue;
    cues.add(
      CaptionCue(
        id: '$idPrefix-${cues.length + 1}',
        start: fromMs / 1000.0,
        end: toMs / 1000.0,
        text: cleanCaptionText(text),
        words: _parseWords(segment['tokens']),
      ),
    );
  }
  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}

/// Group whisper `-ojf` tokens into words with real timing.
/// Tokens starting with a space begin a new word; sub-word pieces and
/// punctuation attach to the current word. Special tokens (`[_BEG_]`
/// etc.) are dropped. Returns empty when token data is absent — word
/// timing is never invented.
List<CaptionWord> _parseWords(Object? rawTokens) {
  if (rawTokens is! List) return const [];
  final words = <CaptionWord>[];
  String? text;
  double? startMs;
  double? endMs;
  void flush() {
    final t = text?.trim() ?? '';
    if (t.isNotEmpty && startMs != null && endMs != null && endMs! > startMs!) {
      words.add(
        CaptionWord(text: t, start: startMs! / 1000.0, end: endMs! / 1000.0),
      );
    }
    text = null;
    startMs = null;
    endMs = null;
  }

  for (final raw in rawTokens) {
    if (raw is! Map<String, dynamic>) continue;
    final token = raw['text'] as String? ?? '';
    if (token.trim().isEmpty || token.trim().startsWith('[_')) continue;
    final offsets = raw['offsets'];
    if (offsets is! Map<String, dynamic>) continue;
    final from = (offsets['from'] as num?)?.toDouble();
    final to = (offsets['to'] as num?)?.toDouble();
    if (from == null || to == null) continue;
    if (token.startsWith(' ') && text != null) flush();
    text = (text ?? '') + token;
    startMs ??= from;
    endMs = to;
  }
  flush();
  return words;
}

/// A local speech-recognition runner. Implementations wrap a bundled
/// whisper.cpp binary (sidecar) or sherpa-onnx; until one is bundled,
/// [UnavailableWhisperRunner] refuses honestly.
abstract class WhisperRunner {
  bool get isAvailable;

  /// Human-readable availability, shown in the Auto Caption panel.
  String get statusLabel;

  /// Transcribe [wavPath] with the model at [modelPath]; returns cues
  /// on the timeline (the WAV already follows timeline order).
  Future<List<CaptionCue>> transcribe({
    required String modelPath,
    required String wavPath,
    required CaptionLanguage language,
    void Function(String stage)? onProgress,
  });
}

/// Honest default until a whisper.cpp sidecar binary is bundled and
/// verified per platform (next packaging step; see docs/ai-models.md).
class UnavailableWhisperRunner implements WhisperRunner {
  const UnavailableWhisperRunner([this._status]);

  final String? _status;

  @override
  bool get isAvailable => false;

  @override
  String get statusLabel =>
      _status ??
      'Whisper runner not found — model download works, '
          'transcription needs the whisper-cli sidecar.';

  @override
  Future<List<CaptionCue>> transcribe({
    required String modelPath,
    required String wavPath,
    required CaptionLanguage language,
    void Function(String stage)? onProgress,
  }) async {
    throw StateError(statusLabel);
  }
}

/// Process-backed whisper.cpp runner: runs `whisper-cli` (or a bundled
/// sidecar path) through the injected [ProcessStarter], then parses the
/// JSON it writes. The starter and file reader are injected so the
/// whole flow is unit-testable with fakes; the native wiring supplies
/// `dart:io` implementations.
class ProcessWhisperRunner implements WhisperRunner {
  ProcessWhisperRunner({
    required this.executable,
    required this.starter,
    required this.readTextFile,
    required this.tempWavPath,
    required this.tempOutputBasePath,
  });

  /// Path to whisper-cli (bundled sidecar or found on PATH).
  final String executable;
  final ProcessStarter starter;

  /// Reads the JSON file whisper.cpp wrote (`<outputBase>.json`).
  final Future<String> Function(String path) readTextFile;

  /// Where the extracted WAV / transcript JSON live during the job.
  final String tempWavPath;
  final String tempOutputBasePath;

  ProcessHandle? _running;

  /// Kill the running whisper-cli process, if any.
  void cancel() => _running?.kill();

  @override
  bool get isAvailable => executable.isNotEmpty;

  @override
  String get statusLabel => isAvailable
      ? 'Whisper runner: $executable (on-device)'
      : 'Whisper runner not found.';

  @override
  Future<List<CaptionCue>> transcribe({
    required String modelPath,
    required String wavPath,
    required CaptionLanguage language,
    void Function(String stage)? onProgress,
  }) async {
    if (!isAvailable) throw StateError(statusLabel);
    onProgress?.call('Transcribing on-device…');
    final handle = await starter(
      executable,
      whisperArgs(
        modelPath: modelPath,
        wavPath: wavPath,
        outputBasePath: tempOutputBasePath,
        language: language,
      ),
    );
    _running = handle;
    final stderr = StringBuffer();
    final stderrDone = handle.stderrLines.listen(stderr.write).asFuture<void>();
    final stdoutDone = handle.stdoutLines.drain<void>();
    final exit = await handle.exitCode;
    _running = null;
    await Future.wait([stderrDone, stdoutDone]);
    if (exit != 0) {
      throw StateError(
        'Whisper failed (exit $exit): ${stderr.toString().trim()}',
      );
    }
    final json = await readTextFile('$tempOutputBasePath.json');
    return parseWhisperJson(json);
  }
}

/// Why an auto-caption run cannot start, or null when it can.
String? autoCaptionBlocker({
  required ModelManager models,
  required WhisperRunner runner,
  required List<Clip> clips,
  String modelId = 'freecoco-asr-fp16',
}) {
  if (clips.isEmpty) return 'Add a clip to the timeline first.';
  if (clips.any((c) => c.isDemo)) {
    return 'Demo clips have no real audio. Import a real video first.';
  }
  if (models.stateOf(modelId) != ModelState.installed) {
    return 'Install the caption model first (one-time download, '
        'then fully offline).';
  }
  if (modelId == freecocoModelId &&
      models.stateOf(freecocoVocabId) != ModelState.installed) {
    return 'Install the freecoco vocabulary pack too (small, '
        'one-time download).';
  }
  if (!runner.isAvailable) return runner.statusLabel;
  return null;
}

/// freecoco Burmese ASR catalog ids (default Burmese caption engine
/// since v0.1.38; Whisper stays for English/multilingual).
const String freecocoModelId = 'freecoco-asr-fp16';
const String freecocoVocabId = 'freecoco-vocab';

/// mm-cut-asr sidecar argument list.
List<String> freecocoArgs({
  required String modelPath,
  required String vocabPath,
  required String wavPath,
  required String outputJsonPath,
}) => [
  '--model',
  modelPath,
  '--vocab',
  vocabPath,
  '--wav',
  wavPath,
  '--output',
  outputJsonPath,
];

/// Parse mm-cut-asr JSON: {"segments":[{"startMs":..,"endMs":..,"text":..}]}
/// Segment times are VAD chunk boundaries (<=10s), real media times.
List<CaptionCue> parseFreecocoJson(
  String jsonText, {
  String idPrefix = 'auto',
}) {
  final decoded = jsonDecode(jsonText);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('ASR output is not a JSON object.');
  }
  final segments = decoded['segments'];
  if (segments is! List) {
    throw const FormatException('ASR output has no segments list.');
  }
  final cues = <CaptionCue>[];
  for (final segment in segments) {
    if (segment is! Map<String, dynamic>) continue;
    final text = (segment['text'] as String? ?? '').trim();
    if (text.isEmpty) continue;
    final fromMs = (segment['startMs'] as num?)?.toDouble();
    final toMs = (segment['endMs'] as num?)?.toDouble();
    if (fromMs == null || toMs == null || toMs <= fromMs) continue;
    final words = <CaptionWord>[];
    final rawWords = segment['words'];
    if (rawWords is List) {
      for (final w in rawWords) {
        if (w is! Map<String, dynamic>) continue;
        final wt = (w['text'] as String? ?? '').trim();
        final ws = (w['startMs'] as num?)?.toDouble();
        final we = (w['endMs'] as num?)?.toDouble();
        if (wt.isEmpty || ws == null || we == null || we <= ws) continue;
        words.add(CaptionWord(text: wt, start: ws / 1000.0, end: we / 1000.0));
      }
    }
    cues.add(
      CaptionCue(
        id: '$idPrefix-${cues.length + 1}',
        start: fromMs / 1000.0,
        end: toMs / 1000.0,
        text: cleanCaptionText(text),
        words: words,
      ),
    );
  }
  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}

/// Process-backed freecoco ASR runner (mm-cut-asr sidecar).
class ProcessFreecocoRunner {
  ProcessFreecocoRunner({
    required this.executable,
    required this.starter,
    required this.readTextFile,
    required this.outputJsonPath,
  });
  final String executable;
  final ProcessStarter starter;
  final Future<String> Function(String path) readTextFile;
  final String outputJsonPath;
  ProcessHandle? _running;
  void cancel() => _running?.kill();
  bool get isAvailable => executable.isNotEmpty;
  String get statusLabel => isAvailable
      ? 'Burmese ASR runner: $executable (on-device)'
      : 'Burmese ASR runner not found.';
  Future<List<CaptionCue>> transcribe({
    required String modelPath,
    required String vocabPath,
    required String wavPath,
    void Function(String stage)? onProgress,
  }) async {
    if (!isAvailable) throw StateError(statusLabel);
    onProgress?.call('Transcribing Burmese on-device (freecoco)…');
    final handle = await starter(
      executable,
      freecocoArgs(
        modelPath: modelPath,
        vocabPath: vocabPath,
        wavPath: wavPath,
        outputJsonPath: outputJsonPath,
      ),
    );
    _running = handle;
    final stderr = StringBuffer();
    final stderrDone = handle.stderrLines.listen(stderr.write).asFuture<void>();
    final stdoutDone = handle.stdoutLines.drain<void>();
    final exit = await handle.exitCode;
    _running = null;
    await Future.wait([stderrDone, stdoutDone]);
    if (exit != 0) {
      throw StateError(
        'Burmese ASR failed (exit $exit): ${stderr.toString().trim()}',
      );
    }
    return parseFreecocoJson(await readTextFile(outputJsonPath));
  }
}
