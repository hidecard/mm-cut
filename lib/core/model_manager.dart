import 'models.dart';

/// On-device AI model management (stage 2 interface, defined now).
///
/// Principle: models are downloaded once from a public file host, verified
/// by SHA-256, cached in app storage, and then run fully offline. There is
/// no inference API, no API key and no per-use fee — ever.
enum ModelState { notInstalled, downloading, installed, failed }

class ModelSpec {
  const ModelSpec({
    required this.id,
    required this.job,
    required this.displayName,
    required this.approxSizeMb,
    required this.license,
    required this.commercialUseAllowed,
  });

  final String id;
  final AiJobKind job;
  final String displayName;
  final int approxSizeMb;
  final String license;

  /// False for e.g. Meta MMS-TTS (CC BY-NC 4.0): usable for personal
  /// testing, but a public/commercial build must ship an Apache/MIT voice.
  final bool commercialUseAllowed;
}

/// Candidate models per job. Final picks are verified in stage 2; sizes are
/// approximate one-time downloads. See docs/ai-models.md.
const List<ModelSpec> modelCatalog = [
  ModelSpec(
    id: 'whisper-base',
    job: AiJobKind.autoCaption,
    displayName: 'Whisper base (multilingual, Burmese + English)',
    approxSizeMb: 80,
    license: 'MIT',
    commercialUseAllowed: true,
  ),
  ModelSpec(
    id: 'whisper-small',
    job: AiJobKind.autoCaption,
    displayName: 'Whisper small (better Burmese accuracy, slower)',
    approxSizeMb: 250,
    license: 'MIT',
    commercialUseAllowed: true,
  ),
  ModelSpec(
    id: 'mediapipe-selfie-segmenter',
    job: AiJobKind.backgroundRemove,
    displayName: 'MediaPipe selfie segmenter (fast preview)',
    approxSizeMb: 1,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
  ),
  ModelSpec(
    id: 'modnet-matting',
    job: AiJobKind.backgroundRemove,
    displayName: 'MODNet portrait matting (quality export)',
    approxSizeMb: 13,
    license: 'Apache-2.0',
    commercialUseAllowed: true,
  ),
  ModelSpec(
    id: 'burmese-tts-apache',
    job: AiJobKind.aiVoice,
    displayName: 'Burmese TTS, Apache-licensed voice (sherpa-onnx)',
    approxSizeMb: 60,
    license: 'Apache-2.0 (target)',
    commercialUseAllowed: true,
  ),
  ModelSpec(
    id: 'mms-tts-mya',
    job: AiJobKind.aiVoice,
    displayName: 'Meta MMS-TTS Burmese (personal testing only)',
    approxSizeMb: 57,
    license: 'CC BY-NC 4.0',
    commercialUseAllowed: false,
  ),
];

abstract class ModelManager {
  List<ModelSpec> catalogFor(AiJobKind job);
  ModelState stateOf(String modelId);

  /// Download + SHA-256-verify + cache a model. Stage 2 implementation.
  Future<void> install(String modelId);
  Future<void> remove(String modelId);
}

/// v0.1 implementation: honest empty state. Nothing is installed and
/// install() refuses rather than pretending.
class EmptyModelManager implements ModelManager {
  const EmptyModelManager();

  @override
  List<ModelSpec> catalogFor(AiJobKind job) =>
      modelCatalog.where((m) => m.job == job).toList();

  void _requireKnown(String modelId) {
    if (!modelCatalog.any((m) => m.id == modelId)) {
      throw ArgumentError('Unknown model id: $modelId');
    }
  }

  @override
  ModelState stateOf(String modelId) {
    _requireKnown(modelId);
    return ModelState.notInstalled;
  }

  @override
  Future<void> install(String modelId) async {
    _requireKnown(modelId);
    throw StateError('Model download arrives in stage 2 (model: $modelId).');
  }

  @override
  Future<void> remove(String modelId) async {
    _requireKnown(modelId);
  }
}
