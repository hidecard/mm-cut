import 'dart:typed_data';

import 'models.dart';
import 'sha256.dart';

/// On-device AI model management.
///
/// Principle: models are downloaded once from a public file host, verified
/// by SHA-256, cached in app storage, and then run fully offline. There is
/// no inference API, no API key and no per-use fee — ever.
///
/// The download/verify/cache state machine below is real and unit-tested
/// (test/model_manager_test.dart). A catalog entry becomes installable
/// only when its [ModelSpec.downloadUrl] and [ModelSpec.sha256] are pinned
/// to a real, verified source; until then the UI keeps the install button
/// disabled with the reason shown — Mm Cut never pretends a model exists.
enum ModelState { notInstalled, downloading, verifying, installed, failed }

class ModelSpec {
  const ModelSpec({
    required this.id,
    required this.job,
    required this.displayName,
    required this.fileName,
    required this.approxSizeMb,
    required this.license,
    required this.commercialUseAllowed,
    this.downloadUrl,
    this.sha256,
    this.sizeBytes,
  });

  final String id;
  final AiJobKind job;
  final String displayName;

  /// File name inside the model cache: `models/<id>/<fileName>`.
  final String fileName;
  final int approxSizeMb;
  final String license;

  /// False for e.g. Meta MMS-TTS (CC BY-NC 4.0): usable for personal
  /// testing, but a public/commercial build must ship an Apache/MIT voice.
  final bool commercialUseAllowed;

  /// Pinned one-time download source. Null until the exact model file and
  /// host are verified; a null URL means "not installable yet".
  final String? downloadUrl;

  /// Expected SHA-256 (lowercase hex) of the downloaded file. Null until
  /// pinned together with [downloadUrl].
  final String? sha256;

  /// Exact expected size in bytes, when pinned. Drives download progress.
  final int? sizeBytes;

  /// A model can be installed only with a real URL *and* checksum.
  bool get installable =>
      downloadUrl != null &&
      downloadUrl!.isNotEmpty &&
      sha256 != null &&
      sha256!.length == 64;

  /// Why install is unavailable, or null when [installable].
  String? get unavailableReason => installable
      ? null
      : 'Download source not pinned yet — model file, host and SHA-256 '
            'are verified before this button is enabled. '
            'See docs/ai-models.md.';

  /// Cache-relative path of the installed model file.
  String get cachePath => 'models/$id/$fileName';
}

/// Candidate models per job. Final picks are verified before their
/// download URL + SHA-256 are pinned here; sizes are approximate one-time
/// downloads. See docs/ai-models.md.
const List<ModelSpec> modelCatalog = [
  ModelSpec(
    id: 'freecoco-asr-fp16',
    job: AiJobKind.autoCaption,
    displayName: 'freecoco Burmese ASR (recommended, best human speech)',
    fileName: 'freecoco-asr-fp16.onnx',
    approxSizeMb: 39,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
    // freococo myanmar_asr (Apache-2.0), ONNX export by thura2,
    // fp16 conversion by Mm Speech; hosted on mm-speech models-v1
    // (verified live 2026-12-16). Mm Speech M0 spike on real human
    // Burmese (FLEURS+OpenSLR-80, 17 clips <=12s): CER 1.50% vs
    // Whisper fine-tune base 78% — hence the new default. Needs the
    // freecoco-vocab pack below too. docs/ai-models.md.
    downloadUrl:
        'https://github.com/hidecard/mm-speech/releases/download/models-v1/freecoco-asr-fp16.onnx',
    sha256: '0c0a365e07eac0939c0a4f996fd6e9dcdbe456e48bdee13b6c213d5f9ae22e40',
    sizeBytes: 39336215,
  ),
  ModelSpec(
    id: 'freecoco-vocab',
    job: AiJobKind.autoCaption,
    displayName: 'freecoco Burmese vocabulary (needed with ASR above)',
    fileName: 'freecoco-vocab.json',
    approxSizeMb: 1,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
    downloadUrl:
        'https://github.com/hidecard/mm-speech/releases/download/models-v1/freecoco-vocab.json',
    sha256: '5154e188dec1e665f0d6411f003ba91bbdf62757f45c5188f39d018e058a4e8e',
    sizeBytes: 60989,
  ),
  ModelSpec(
    id: 'whisper-burmese-base-q5',
    job: AiJobKind.autoCaption,
    displayName: 'Whisper Burmese base q5 (legacy Burmese option)',
    fileName: 'ggml-burmese-base-q5_0.bin',
    approxSizeMb: 55,
    license: 'Apache-2.0 (fine-tune) / MIT (OpenAI Whisper)',
    commercialUseAllowed: true,
    // Burmese fine-tune of OpenAI Whisper base by myandev
    // (myandev/Whisper-Base-ASR, Apache-2.0), converted to ggml and
    // q5_0-quantized by Mm Cut; hosted on the models-v1 release.
    // Smoke 2026-12-15: near-exact on a 2.15s synthesized Burmese
    // sample (one syllable off); real human speech untested.
    // Attribution: myandev + OpenAI Whisper (MIT). docs/ai-models.md.
    downloadUrl:
        'https://github.com/hidecard/mm-cut/releases/download/models-v1/ggml-burmese-base-q5_0.bin',
    sha256: '3ba2d84d5a512c4e391ec45cd50d07d14ffd4b48760e0ab06dd4fcdd3377319e',
    sizeBytes: 55295450,
  ),
  ModelSpec(
    id: 'whisper-burmese-small-q5',
    job: AiJobKind.autoCaption,
    displayName: 'Whisper Burmese small q5 (best Burmese quality, slower)',
    fileName: 'ggml-burmese-small-q5_0.bin',
    approxSizeMb: 175,
    license: 'Apache-2.0 (fine-tune) / MIT (OpenAI Whisper)',
    commercialUseAllowed: true,
    // Burmese fine-tune of OpenAI Whisper small by thantzinphyo
    // (thantzinphyo/Whisper-Small-ASR, Apache-2.0), converted to
    // ggml and q5_0-quantized by Mm Cut; hosted on models-v1.
    // Smoke 2026-12-15: exact transcript of a 2.15s synthesized
    // Burmese sample; real human speech untested.
    // Attribution: thantzinphyo + OpenAI Whisper (MIT).
    downloadUrl:
        'https://github.com/hidecard/mm-cut/releases/download/models-v1/ggml-burmese-small-q5_0.bin',
    sha256: 'bfe666fdb038b10f9ab7203d01e7d2861b68e0fd65c726eb458260f19720bb8f',
    sizeBytes: 175209680,
  ),
  ModelSpec(
    id: 'whisper-base',
    job: AiJobKind.autoCaption,
    displayName: 'Whisper base (multilingual, Burmese + English)',
    fileName: 'ggml-base.bin',
    approxSizeMb: 148,
    license: 'MIT',
    commercialUseAllowed: true,
    // Pinned 2026-12-15 from the official whisper.cpp model host and
    // verified firsthand: downloaded 147,951,465 bytes, ggml magic,
    // SHA-256 below, HF repo card license MIT. See docs/ai-models.md.
    downloadUrl:
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin',
    sha256: '60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe',
    sizeBytes: 147951465,
  ),
  ModelSpec(
    id: 'whisper-small',
    job: AiJobKind.autoCaption,
    displayName: 'Whisper small (multilingual, slower)',
    fileName: 'ggml-small.bin',
    approxSizeMb: 488,
    license: 'MIT',
    commercialUseAllowed: true,
    // Pinned 2026-12-15 from the official whisper.cpp model host and
    // verified firsthand: downloaded 487,601,967 bytes, ggml magic,
    // SHA-256 below, HF repo card license MIT. Optional upgrade for
    // Multilingual option; stock Whisper Burmese smoke-tested
    // unusable 2026-12-15 — use the Burmese fine-tunes above for
    // Burmese. See docs/ai-models.md.
    downloadUrl:
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin',
    sha256: '1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b',
    sizeBytes: 487601967,
  ),
  ModelSpec(
    id: 'u2netp',
    job: AiJobKind.backgroundRemove,
    displayName: 'U²-Net portable matting (u2netp, ONNX)',
    fileName: 'u2netp.onnx',
    approxSizeMb: 5,
    license: 'Apache-2.0 (U-2-Net) / MIT (rembg)',
    commercialUseAllowed: true,
    // Pinned 2026-12-15 from the rembg release host and verified
    // firsthand: downloaded 4,574,861 bytes, ONNX protobuf header,
    // SHA-256 below, U-2-Net LICENSE Apache-2.0 and rembg LICENSE
    // MIT checked. See docs/ai-models.md.
    downloadUrl:
        'https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx',
    sha256: '309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8',
    sizeBytes: 4574861,
  ),
  ModelSpec(
    id: 'mediapipe-selfie-segmenter',
    job: AiJobKind.backgroundRemove,
    displayName: 'MediaPipe selfie segmenter (fast preview)',
    fileName: 'selfie_segmenter.tflite',
    approxSizeMb: 1,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
  ),
  ModelSpec(
    id: 'modnet-matting',
    job: AiJobKind.backgroundRemove,
    displayName: 'MODNet portrait matting (quality export)',
    fileName: 'modnet.onnx',
    approxSizeMb: 13,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
  ),
  ModelSpec(
    id: 'nara-mini-shoon',
    job: AiJobKind.aiVoice,
    displayName: 'Nara Mini v1 Burmese voice — Shoon (ONNX package)',
    fileName: 'nara-mini-1-shoon.nara',
    approxSizeMb: 173,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
    // Pinned 2026-12-15 from the official HF repo and verified
    // firsthand: downloaded 173,121,142 bytes, zip containing
    // encoder.onnx/decoder.onnx/voice.json/manifest.json, SHA-256
    // below matches upstream SHA256SUMS, LICENSE is Apache-2.0 and
    // NOTICE credits Nara contributors / Kokoro / VoxCPM2.
    // Attribution must be preserved on redistribution.
    // See docs/ai-models.md.
    downloadUrl:
        'https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-shoon.nara',
    sha256: 'e31d74e809b4129d976c261105a8f9faa7c4cf772738c66f34d0e9cd0e978ce4',
    sizeBytes: 173121142,
  ),
  // The other three Nara Mini v1 voices were pinned 2026-12-15 the
  // same way as Shoon: each downloaded firsthand, size + SHA-256
  // matching upstream SHA256SUMS, zip with encoder.onnx/decoder.onnx/
  // voice.json/manifest.json, Apache-2.0 with NOTICE attribution.
  ModelSpec(
    id: 'nara-mini-thazin',
    job: AiJobKind.aiVoice,
    displayName: 'Nara Mini v1 Burmese voice — Thazin (ONNX package)',
    fileName: 'nara-mini-1-thazin.nara',
    approxSizeMb: 173,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
    downloadUrl:
        'https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-thazin.nara',
    sha256: '7a5ebd0fada86a1c603d644a1964b41602593a59d337ab2b5380fc26225854ea',
    sizeBytes: 173128771,
  ),
  ModelSpec(
    id: 'nara-mini-ko-banyar',
    job: AiJobKind.aiVoice,
    displayName: 'Nara Mini v1 Burmese voice — Ko Banyar (ONNX package)',
    fileName: 'nara-mini-1-ko-banyar.nara',
    approxSizeMb: 173,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
    downloadUrl:
        'https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-ko-banyar.nara',
    sha256: 'dbddc4d0f17787ac4f29806d0c0a05317bc1560acaaf23f5fd56a25e65b31f73',
    sizeBytes: 173125747,
  ),
  ModelSpec(
    id: 'nara-mini-htet-myat',
    job: AiJobKind.aiVoice,
    displayName: 'Nara Mini v1 Burmese voice — Htet Myat (ONNX package)',
    fileName: 'nara-mini-1-htet-myat.nara',
    approxSizeMb: 173,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
    downloadUrl:
        'https://huggingface.co/YeeNyunn/nara-mini-v1/resolve/main/packages/nara-mini-1-htet-myat.nara',
    sha256: 'e8eb76f4f08e5f5863ecb0153e7bde346e54b3eb5478c37c08ce4eb0a773a919',
    sizeBytes: 173127303,
  ),
  // English voice pinned 2026-12-17: Piper en_US-ljspeech-medium,
  // downloaded firsthand (63,531,379 B) from rhasspy/piper-voices;
  // MODEL_CARD: LJ Speech dataset public domain, trained from
  // scratch. Phonemization is CMUdict (BSD-2-Clause) in our own
  // runner — no espeak-ng (GPL) bundled. Needs config + dict below.
  ModelSpec(
    id: 'piper-en-ljspeech',
    job: AiJobKind.aiVoice,
    displayName: 'English voice — LJ Speech (Piper, public domain)',
    fileName: 'en_US-ljspeech-medium.onnx',
    approxSizeMb: 64,
    license: 'Public domain (LJ Speech dataset)',
    commercialUseAllowed: true,
    downloadUrl:
        'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/ljspeech/medium/en_US-ljspeech-medium.onnx',
    sha256: '6f52a751e2349abe7a76735eb09dc1875298c77ea2342ffd2fef79ff81b87f22',
    sizeBytes: 63531379,
  ),
  ModelSpec(
    id: 'piper-en-config',
    job: AiJobKind.aiVoice,
    displayName: 'English voice config (needed with LJ Speech above)',
    fileName: 'en_US-ljspeech-medium.onnx.json',
    approxSizeMb: 1,
    license: 'Public domain (LJ Speech dataset)',
    commercialUseAllowed: true,
    downloadUrl:
        'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/ljspeech/medium/en_US-ljspeech-medium.onnx.json',
    sha256: '141d612cc0a95ed7efc1ca936b845c2364967f2e9217c5dbfcf69fc4d6c65860',
    sizeBytes: 4972,
  ),
  ModelSpec(
    id: 'cmudict-en',
    job: AiJobKind.aiVoice,
    displayName: 'English pronunciation dictionary (CMUdict, needed)',
    fileName: 'cmudict.dict',
    approxSizeMb: 4,
    license: 'BSD-2-Clause (Carnegie Mellon University)',
    commercialUseAllowed: true,
    downloadUrl:
        'https://raw.githubusercontent.com/cmusphinx/cmudict/master/cmudict.dict',
    sha256: '81917843c7f44ce2b094ac63873c2c7a4cf802040792c455ba3ca406891c3d22',
    sizeBytes: 3618488,
  ),
  ModelSpec(
    id: 'mms-tts-mya',
    job: AiJobKind.aiVoice,
    displayName: 'Meta MMS-TTS Burmese (personal testing only)',
    fileName: 'mms-tts-mya.onnx',
    approxSizeMb: 57,
    license: 'CC BY-NC 4.0',
    commercialUseAllowed: false,
  ),
];

/// Streams model bytes from a URL. Implemented with `dart:io` HttpClient
/// on native platforms (model_downloader_io.dart); tests use a fake.
abstract class ModelDownloader {
  Stream<List<int>> download(Uri url);
}

/// Where verified model files live, addressed by [ModelSpec.cachePath].
/// Native builds back this with the app-support directory; tests and the
/// web preview use [InMemoryModelStorage].
abstract class ModelStorage {
  /// Absolute filesystem path for sidecar processes, null if the
  /// storage has no real path (in-memory/web).
  String? absolutePath(String cachePath) => null;
  Future<bool> exists(String cachePath);
  Future<void> write(String cachePath, List<int> bytes);
  Future<Uint8List?> read(String cachePath);
  Future<void> delete(String cachePath);
}

class InMemoryModelStorage implements ModelStorage {
  final Map<String, Uint8List> _files = {};

  @override
  String? absolutePath(String cachePath) => null;

  @override
  Future<bool> exists(String cachePath) async => _files.containsKey(cachePath);

  @override
  Future<void> write(String cachePath, List<int> bytes) async {
    _files[cachePath] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List?> read(String cachePath) async => _files[cachePath];

  @override
  Future<void> delete(String cachePath) async {
    _files.remove(cachePath);
  }
}

abstract class ModelManager {
  List<ModelSpec> catalogFor(AiJobKind job);
  ModelState stateOf(String modelId);

  /// Download progress 0..1 while downloading, null when unknown/idle.
  double? progressOf(String modelId);

  /// Human-readable failure reason when state is [ModelState.failed].
  String? failureOf(String modelId);

  /// Download + SHA-256-verify + cache a model.
  Future<void> install(String modelId);
  Future<void> remove(String modelId);
}

/// Real model manager: download → verify SHA-256 → cache, with an honest
/// state machine. Refuses (rather than pretending) when a catalog entry
/// has no pinned URL+checksum, and rejects checksum mismatches without
/// caching the bad bytes.
class LocalModelManager implements ModelManager {
  LocalModelManager({
    required this.downloader,
    required this.storage,
    List<ModelSpec> catalog = modelCatalog,
    void Function(String modelId)? onStateChanged,
  }) : _catalog = catalog,
       _onStateChanged = onStateChanged;

  final ModelDownloader downloader;
  final ModelStorage storage;
  final List<ModelSpec> _catalog;
  final void Function(String modelId)? _onStateChanged;

  final Map<String, ModelState> _states = {};
  final Map<String, double?> _progress = {};
  final Map<String, String> _failures = {};

  ModelSpec _spec(String modelId) {
    for (final spec in _catalog) {
      if (spec.id == modelId) return spec;
    }
    throw ArgumentError('Unknown model id: $modelId');
  }

  void _setState(String modelId, ModelState state) {
    _states[modelId] = state;
    _onStateChanged?.call(modelId);
  }

  @override
  List<ModelSpec> catalogFor(AiJobKind job) =>
      _catalog.where((m) => m.job == job).toList();

  @override
  ModelState stateOf(String modelId) {
    _spec(modelId);
    return _states[modelId] ?? ModelState.notInstalled;
  }

  @override
  double? progressOf(String modelId) {
    _spec(modelId);
    return _progress[modelId];
  }

  @override
  String? failureOf(String modelId) {
    _spec(modelId);
    return _failures[modelId];
  }

  /// Cache path of the model file once installed, else null.
  Future<String?> installedPathOf(String modelId) async {
    final spec = _spec(modelId);
    if (!await storage.exists(spec.cachePath)) return null;
    if (stateOf(modelId) != ModelState.installed) {
      _setState(modelId, ModelState.installed);
    }
    return storage.absolutePath(spec.cachePath) ?? spec.cachePath;
  }

  @override
  Future<void> install(String modelId) async {
    final spec = _spec(modelId);
    if (!spec.installable) {
      throw StateError(
        'Model $modelId is not installable yet: ${spec.unavailableReason}',
      );
    }
    final current = stateOf(modelId);
    if (current == ModelState.installed) return;
    if (current == ModelState.downloading || current == ModelState.verifying) {
      throw StateError('Model $modelId is already being installed.');
    }

    _failures.remove(modelId);
    _progress[modelId] = spec.sizeBytes == null ? null : 0;
    _setState(modelId, ModelState.downloading);
    try {
      final bytes = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in downloader.download(
        Uri.parse(spec.downloadUrl!),
      )) {
        bytes.add(chunk);
        received += chunk.length;
        final total = spec.sizeBytes;
        if (total != null && total > 0) {
          _progress[modelId] = (received / total).clamp(0, 1).toDouble();
          _onStateChanged?.call(modelId);
        }
      }
      final data = bytes.takeBytes();

      _setState(modelId, ModelState.verifying);
      final actual = sha256Hex(data);
      if (actual != spec.sha256!.toLowerCase()) {
        // Never cache unverified bytes.
        await storage.delete(spec.cachePath);
        _failures[modelId] =
            'SHA-256 mismatch (expected ${spec.sha256}, got $actual). '
            'Download discarded.';
        _progress[modelId] = null;
        _setState(modelId, ModelState.failed);
        throw StateError(_failures[modelId]!);
      }

      await storage.write(spec.cachePath, data);
      _progress[modelId] = null;
      _setState(modelId, ModelState.installed);
    } catch (error) {
      if (stateOf(modelId) != ModelState.failed) {
        _failures[modelId] = 'Download failed: $error';
        _progress[modelId] = null;
        _setState(modelId, ModelState.failed);
      }
      rethrow;
    }
  }

  /// Model update check (v0.3.2): re-hashes every installed,
  /// pinned model file and returns ids whose bytes no longer
  /// match the catalog SHA-256 — i.e. an older/corrupt copy that
  /// a re-download would update. Matching files are up to date;
  /// not-installed models are not "updates". Explicit call only
  /// (hashing a 170 MB voice takes a moment), never on launch.
  Future<List<String>> modelsNeedingUpdate() async {
    final stale = <String>[];
    for (final spec in _catalog) {
      if (!spec.installable) continue;
      final bytes = await storage.read(spec.cachePath);
      if (bytes == null) continue;
      if (sha256Hex(bytes) != spec.sha256!.toLowerCase()) {
        stale.add(spec.id);
      }
    }
    return stale;
  }

  /// Re-downloads a model even when already installed (the update
  /// action for [modelsNeedingUpdate]). Same verify-before-cache
  /// rule as [install]; on failure the old file is already gone,
  /// so the state honestly shows failed/not-installed.
  Future<void> updateModel(String modelId) async {
    await remove(modelId);
    await install(modelId);
  }

  @override
  Future<void> remove(String modelId) async {
    final spec = _spec(modelId);
    await storage.delete(spec.cachePath);
    _failures.remove(modelId);
    _progress[modelId] = null;
    _setState(modelId, ModelState.notInstalled);
  }
}

/// Downloader used until a native HTTP implementation is wired in the app
/// entry point. Refuses honestly instead of faking a download.
class UnavailableModelDownloader implements ModelDownloader {
  const UnavailableModelDownloader();

  @override
  Stream<List<int>> download(Uri url) {
    throw StateError(
      'No model downloader is wired in this build yet (url: $url).',
    );
  }
}

/// Friendly Burmese+English message for a failed model install.
/// Raw exceptions (e.g. `SocketException: Failed host lookup`) mean
/// nothing to most users; the detail is kept small at the end.
String friendlyModelInstallError(Object error) {
  final text = error.toString();
  final lower = text.toLowerCase();
  final network =
      lower.contains('socketexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection') ||
      lower.contains('network') ||
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('handshake') ||
      lower.contains('certificate');
  if (network) {
    return 'Download failed — no connection. အင်တာနက် စစ်ပါ '
        '(Wi-Fi/mobile data, VPN off/on) then tap Install again. '
        'Model က တစ်ခါ download ပြီးရင် offline သုံးလို့ရပါတယ်။ '
        'Detail: $text';
  }
  if (lower.contains('http 4') || lower.contains('http 5')) {
    return 'Download failed — server error. ခဏနေမှ ပြန်စမ်းပါ။ '
        'Detail: $text';
  }
  if (lower.contains('checksum') || lower.contains('sha-256')) {
    return 'Download corrupted — file check failed. ပြန် download '
        'လုပ်ပါ။ Detail: $text';
  }
  return 'Install failed. ပြန်စမ်းကြည့်ပါ။ Detail: $text';
}
