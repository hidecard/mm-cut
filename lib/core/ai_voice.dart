import 'export_executor.dart';
import 'model_manager.dart';
import 'models.dart';

/// Offline Burmese AI voice groundwork: on-device TTS, no API.
///
/// Pipeline (all local): the user types Burmese/English text → text is
/// normalized here → a local TTS runner (Nara Mini v1 ONNX package,
/// Apache-2.0, pinned in the catalog) synthesizes a WAV → the WAV is
/// probed for its real duration and added to the timeline as a voice
/// clip. No Edge TTS / cloud endpoint is ever used.
///
/// Honesty rules, same as the rest of Mm Cut:
/// - The job refuses when the text is empty, the voice model is not
///   installed, or no TTS runner is available, with the exact reason.
///   It never fabricates audio or a clip duration.
/// - The Nara Mini v1 "Shoon" voice package is pinned + installable
///   (verified download, SHA-256, Apache-2.0 LICENSE + NOTICE checked
///   — see docs/ai-models.md), but the ONNX TTS sidecar is not bundled
///   yet, so Generate stays honestly disabled until packaging lands.
/// - Meta MMS-TTS Burmese stays flagged CC BY-NC (non-commercial) and
///   is never the default voice in a public/commercial build.

/// The four preset Nara Mini v1 voices. Only [shoon] is pinned in the
/// catalog so far (downloaded + SHA-256-verified firsthand); the other
/// packages are added the same verified way before they can install.
enum NaraVoice {
  shoon('shoon', 'Shoon', 'nara-mini-shoon'),
  thazin('thazin', 'Thazin', 'nara-mini-thazin'),
  koBanyar('ko-banyar', 'Ko Banyar', 'nara-mini-ko-banyar'),
  htetMyat('htet-myat', 'Htet Myat', 'nara-mini-htet-myat');

  const NaraVoice(this.id, this.label, this.modelId);
  final String id;
  final String label;

  /// Catalog id in [modelCatalog] for this voice's model package.
  final String modelId;
}

const _myanmarDigits = {
  '၀': 'သုည',
  '၁': 'တစ်',
  '၂': 'နှစ်',
  '၃': 'သုံး',
  '၄': 'လေး',
  '၅': 'ငါး',
  '၆': 'ခြောက်',
  '၇': 'ခုနစ်',
  '၈': 'ရှစ်',
  '၉': 'ကိုး',
};
const _asciiDigits = {
  '0': 'သုည',
  '1': 'တစ်',
  '2': 'နှစ်',
  '3': 'သုံး',
  '4': 'လေး',
  '5': 'ငါး',
  '6': 'ခြောက်',
  '7': 'ခုနစ်',
  '8': 'ရှစ်',
  '9': 'ကိုး',
};

/// Conservative Burmese text normalization before synthesis.
///
/// The Nara frontend does its own Burmese G2P and number verbalization,
/// so this layer only does safe, reversible cleanup:
/// - collapse runs of whitespace/newlines to single spaces, trim;
/// - map Burmese sentence punctuation `။` / `၊` to `.` / `,` so the
///   runner's sentence splitter sees clear boundaries;
/// - spell standalone digit runs digit-by-digit in Burmese words
///   (phone-number style) ONLY when the run is 5+ digits or mixed
///   Myanmar/ASCII — short numbers are left for the model's own
///   Burmese number reading (e.g. ၂၀၂၆ as a year), which is smarter
///   than digit spelling.
/// Returns '' for empty/whitespace-only input; callers must refuse.
String normalizeBurmeseText(String input) {
  var text = input.replaceAll(RegExp(r'\s+'), ' ').trim();
  text = text.replaceAll('။', '.').replaceAll('၊', ',');
  text = text.replaceAllMapped(RegExp(r'[0-9၀-၉]+'), (match) {
    final run = match.group(0)!;
    final mixed =
        run.contains(RegExp(r'[0-9]')) && run.contains(RegExp(r'[၀-၉]'));
    if (run.length < 5 && !mixed) return run;
    return run
        .split('')
        .map((c) => _myanmarDigits[c] ?? _asciiDigits[c] ?? c)
        .join(' ');
  });
  // No space before sentence punctuation, one space after.
  text = text.replaceAll(RegExp(r' +([.,!?])'), r'$1');
  text = text.replaceAllMapped(
    RegExp(r'([.,!?])(?=\S)'),
    (m) => '${m.group(1)} ',
  );
  return text.trim();
}

/// Split normalized text into synthesis chunks on sentence boundaries.
/// Long passages are synthesized piece by piece (the model card notes
/// long text is processed in shorter pieces); empty chunks are dropped.
List<String> splitVoiceSentences(String normalized) {
  return normalized
      .split(RegExp(r'(?<=[.!?])\s+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

/// Argument list for the ONNX TTS sidecar: synthesize [text] with the
/// voice package at [modelPath] into [outputWavPath].
List<String> ttsArgs({
  required String modelPath,
  required String voiceId,
  required String text,
  required String outputWavPath,
}) {
  if (text.trim().isEmpty) {
    throw ArgumentError('Text to speak must not be empty.');
  }
  return [
    '--model',
    modelPath,
    '--voice',
    voiceId,
    '--text',
    text,
    '--output',
    outputWavPath,
  ];
}

/// Build the timeline clip for a synthesized voice WAV. [durationSeconds]
/// must come from probing the real WAV (media probe / ffprobe); an
/// unknown or non-positive duration is refused, never guessed.
Clip voiceClipFromWav({
  required String id,
  required String wavPath,
  required double? durationSeconds,
  required String voiceLabel,
}) {
  if (durationSeconds == null ||
      !durationSeconds.isFinite ||
      durationSeconds <= 0) {
    throw ArgumentError(
      'Voice WAV duration is unknown — probe the file before adding '
      'it to the timeline.',
    );
  }
  return Clip(
    id: id,
    name: 'AI voice ($voiceLabel)',
    sourcePath: wavPath,
    sourceDuration: durationSeconds,
  );
}

/// A local TTS runner. Implementations wrap a bundled ONNX runtime
/// sidecar (sherpa-onnx / Nara frontend); until one is bundled,
/// [UnavailableTtsRunner] refuses honestly.
abstract class TtsRunner {
  bool get isAvailable;

  /// Human-readable availability, shown in the AI Voice panel.
  String get statusLabel;

  /// Synthesize [text] with the voice package at [modelPath] into
  /// [outputWavPath]; returns the WAV path.
  Future<String> synthesize({
    required String modelPath,
    required String voiceId,
    required String text,
    required String outputWavPath,
    void Function(String stage)? onProgress,
  });
}

/// Honest default until an ONNX TTS sidecar is bundled and verified
/// per platform (next packaging step; see docs/ai-models.md).
class UnavailableTtsRunner implements TtsRunner {
  const UnavailableTtsRunner([this._status]);

  final String? _status;

  @override
  bool get isAvailable => false;

  @override
  String get statusLabel =>
      _status ??
      'TTS runner not found — voice model download works, '
          'synthesis needs the ONNX sidecar.';

  @override
  Future<String> synthesize({
    required String modelPath,
    required String voiceId,
    required String text,
    required String outputWavPath,
    void Function(String stage)? onProgress,
  }) async {
    throw StateError(statusLabel);
  }
}

/// Process-backed TTS runner: runs the ONNX sidecar through the
/// injected [ProcessStarter] so the flow is unit-testable with fakes;
/// native wiring supplies `dart:io`.
class ProcessTtsRunner implements TtsRunner {
  ProcessTtsRunner({required this.executable, required this.starter});

  /// Path to the TTS sidecar (bundled or found on PATH).
  final String executable;
  final ProcessStarter starter;

  @override
  bool get isAvailable => executable.isNotEmpty;

  @override
  String get statusLabel => isAvailable
      ? 'TTS runner: $executable (on-device)'
      : 'TTS runner not found.';

  @override
  Future<String> synthesize({
    required String modelPath,
    required String voiceId,
    required String text,
    required String outputWavPath,
    void Function(String stage)? onProgress,
  }) async {
    if (!isAvailable) throw StateError(statusLabel);
    final normalized = normalizeBurmeseText(text);
    if (normalized.isEmpty) {
      throw ArgumentError('Text to speak must not be empty.');
    }
    onProgress?.call('Synthesizing voice on-device…');
    final handle = await starter(
      executable,
      ttsArgs(
        modelPath: modelPath,
        voiceId: voiceId,
        text: normalized,
        outputWavPath: outputWavPath,
      ),
    );
    final stderr = StringBuffer();
    final stderrDone = handle.stderrLines.listen(stderr.write).asFuture<void>();
    final stdoutDone = handle.stdoutLines.drain<void>();
    final exit = await handle.exitCode;
    await Future.wait([stderrDone, stdoutDone]);
    if (exit != 0) {
      throw StateError(
        'Voice synthesis failed (exit $exit): ${stderr.toString().trim()}',
      );
    }
    return outputWavPath;
  }
}

/// Why AI voice cannot run yet, or null when it can. Exact reasons,
/// shown in the panel; synthesis is never faked.
String? aiVoiceBlocker({
  required ModelManager models,
  required TtsRunner runner,
  required NaraVoice voice,
  required String text,
}) {
  if (normalizeBurmeseText(text).isEmpty) {
    return 'Type the Burmese or English text to speak first.';
  }
  final spec = modelCatalog.firstWhere(
    (m) => m.id == voice.modelId,
    orElse: () => throw StateError('Unknown voice model ${voice.modelId}'),
  );
  if (!spec.installable) {
    return 'The ${voice.label} voice package is not pinned yet — '
        'its download is verified before install is enabled. '
        'Shoon is pinned and installable now.';
  }
  if (models.stateOf(voice.modelId) != ModelState.installed) {
    return 'Install the ${voice.label} voice model first '
        '(~${spec.approxSizeMb} MB, one-time, then fully offline).';
  }
  if (!runner.isAvailable) return runner.statusLabel;
  return null;
}
