import 'dart:math' as math;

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
/// - All four Nara Mini v1 voice packages are pinned + installable
///   (each verified download, SHA-256 vs upstream SHA256SUMS,
///   Apache-2.0 LICENSE + NOTICE checked — see docs/ai-models.md).
/// - Meta MMS-TTS Burmese stays flagged CC BY-NC (non-commercial) and
///   is never the default voice in a public/commercial build.

/// The four preset Nara Mini v1 voices, all pinned in the catalog
/// (each downloaded + SHA-256-verified firsthand).
enum NaraVoice {
  shoon('shoon', 'Shoon', 'nara-mini-shoon'),
  thazin('thazin', 'Thazin', 'nara-mini-thazin'),
  koBanyar('ko-banyar', 'Ko Banyar', 'nara-mini-ko-banyar'),
  htetMyat('htet-myat', 'Htet Myat', 'nara-mini-htet-myat'),
  englishLj('en-ljspeech', 'English (LJ)', 'piper-en-ljspeech');

  const NaraVoice(this.id, this.label, this.modelId);
  final String id;
  final String label;

  /// Catalog id in [modelCatalog] for this voice's model package.
  final String modelId;

  bool get isEnglish => this == NaraVoice.englishLj;

  /// WAV sample rate this voice synthesizes at (Nara 24 kHz verified,
  /// Piper LJ Speech 22,050 Hz from its config).
  int get sampleRate => isEnglish ? 22050 : 24000;
}

/// Extra catalog files the English voice needs beside its model.
const englishVoiceExtraModelIds = ['piper-en-config', 'cmudict-en'];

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
  String? configPath,
  String? dictPath,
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
    if (configPath != null) ...['--config', configPath],
    if (dictPath != null) ...['--dict', dictPath],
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
    String? configPath,
    String? dictPath,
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
    String? configPath,
    String? dictPath,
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
    String? configPath,
    String? dictPath,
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
        configPath: configPath,
        dictPath: dictPath,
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
        'All four Nara voices are pinned and installable now.';
  }
  if (models.stateOf(voice.modelId) != ModelState.installed) {
    return 'Install the ${voice.label} voice model first '
        '(~${spec.approxSizeMb} MB, one-time, then fully offline).';
  }
  if (voice.isEnglish) {
    for (final extraId in englishVoiceExtraModelIds) {
      if (models.stateOf(extraId) != ModelState.installed) {
        final extra = modelCatalog.firstWhere((m) => m.id == extraId);
        return 'Install "${extra.displayName}" too — the English '
            'voice needs its config + pronunciation dictionary.';
      }
    }
  }
  if (!runner.isAvailable) return runner.statusLabel;
  return null;
}

/// Speed + pitch settings for generated AI voice.
///
/// Applied after synthesis with FFmpeg core filters only (present in
/// every bundled FFmpeg, incl. the plain-LGPL Android build — no
/// librubberband dependency):
/// - pitch: `asetrate` + `aresample` shifts pitch, then `atempo`
///   restores the original duration;
/// - speed: `atempo` time-stretches without changing pitch.
/// Nara Mini v1 WAV output is 24 kHz (verified on synthesized
/// samples), which the asetrate step relies on.
class VoiceFx {
  const VoiceFx({
    this.speed = 1.0,
    this.pitchSemitones = 0.0,
    this.sampleRate = 24000,
  });

  /// Playback speed multiplier, 0.5–2.0.
  final double speed;

  /// Pitch shift in semitones, -6..+6 (duration preserved).
  final double pitchSemitones;

  /// Source WAV sample rate (Nara 24000, Piper English 22050).
  final int sampleRate;

  bool get isDefault => speed == 1.0 && pitchSemitones == 0.0;

  String get label =>
      '${speed.toStringAsFixed(2)}x · '
      '${pitchSemitones >= 0 ? '+' : ''}'
      '${pitchSemitones.toStringAsFixed(0)} st';
}

String _atempoChain(double tempo) {
  // atempo accepts 0.5–100 in modern FFmpeg; chain anyway so older
  // builds (0.5–2.0) also work for the pitch-compensation step.
  final parts = <String>[];
  var remaining = tempo;
  while (remaining < 0.5) {
    parts.add('atempo=0.500');
    remaining /= 0.5;
  }
  while (remaining > 2.0) {
    parts.add('atempo=2.000');
    remaining /= 2.0;
  }
  parts.add('atempo=${remaining.toStringAsFixed(3)}');
  return parts.join(',');
}

/// FFmpeg audio filter chain for [fx], or null when [fx] is default
/// (no processing needed). Throws on out-of-range values.
String? voiceFxFilter(VoiceFx fx) {
  if (fx.speed < 0.5 || fx.speed > 2.0 || !fx.speed.isFinite) {
    throw ArgumentError('Voice speed must be 0.5–2.0x.');
  }
  if (fx.pitchSemitones < -6 ||
      fx.pitchSemitones > 6 ||
      !fx.pitchSemitones.isFinite) {
    throw ArgumentError('Voice pitch must be -6..+6 semitones.');
  }
  if (fx.isDefault) return null;
  final parts = <String>[];
  if (fx.pitchSemitones != 0) {
    // 2^(st/12) frequency factor.
    final factor = math.pow(2, fx.pitchSemitones / 12).toDouble();
    final rate = (fx.sampleRate * factor).round();
    parts.add('asetrate=$rate');
    parts.add('aresample=${fx.sampleRate}');
    parts.add(_atempoChain(1 / factor));
  }
  if (fx.speed != 1.0) parts.add(_atempoChain(fx.speed));
  return parts.join(',');
}

/// FFmpeg plan (starting with literal `ffmpeg`, as the export
/// executor expects) applying [fx] to [inputWavPath].
List<String> voiceFxArgs({
  required String inputWavPath,
  required String outputWavPath,
  required VoiceFx fx,
}) {
  final filter = voiceFxFilter(fx);
  if (filter == null) {
    throw ArgumentError('Default voice FX needs no processing.');
  }
  return [
    'ffmpeg',
    '-y',
    '-i',
    inputWavPath,
    '-af',
    filter,
    '-c:a',
    'pcm_s16le',
    outputWavPath,
  ];
}
