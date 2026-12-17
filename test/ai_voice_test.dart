import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/ai_voice.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';

class _FakeHandle implements ProcessHandle {
  _FakeHandle({this.exit = 0, this.stderr = const []});
  final int exit;
  final List<String> stderr;
  @override
  Stream<String> get stdoutLines => const Stream.empty();
  @override
  Stream<String> get stderrLines => Stream.fromIterable(stderr);
  @override
  Future<int> get exitCode async => exit;
  @override
  bool kill() => true;
}

class _FakeModels implements ModelManager {
  _FakeModels(this.installed);
  final bool installed;
  @override
  List<ModelSpec> catalogFor(AiJobKind job) => const [];
  @override
  ModelState stateOf(String modelId) =>
      installed ? ModelState.installed : ModelState.notInstalled;
  @override
  double? progressOf(String modelId) => null;
  @override
  String? failureOf(String modelId) => null;
  @override
  Future<void> install(String modelId) async {}
  @override
  Future<void> remove(String modelId) async {}
}

void main() {
  group('normalizeBurmeseText', () {
    test('maps Burmese punctuation and collapses whitespace', () {
      expect(
        normalizeBurmeseText('  မင်္ဂလာပါ။\nနေကောင်းလား၊  ကျေးဇူး '),
        'မင်္ဂလာပါ. နေကောင်းလား, ကျေးဇူး',
      );
      expect(normalizeBurmeseText('   '), '');
    });

    test('spells long digit runs, leaves short numbers for the model', () {
      expect(normalizeBurmeseText('၂၀၂၆ ခုနှစ်'), '၂၀၂၆ ခုနှစ်');
      expect(normalizeBurmeseText('09 12345'), '09 တစ် နှစ် သုံး လေး ငါး');
      expect(normalizeBurmeseText('a1၂'), 'aတစ် နှစ်');
    });

    test('splitVoiceSentences drops empty chunks', () {
      expect(splitVoiceSentences('တစ်ကြောင်း. နောက်တစ်ကြောင်း!'), [
        'တစ်ကြောင်း.',
        'နောက်တစ်ကြောင်း!',
      ]);
      expect(splitVoiceSentences(''), isEmpty);
    });
  });

  group('catalog pinning', () {
    test('all four Nara voices pinned Apache-2.0', () {
      final shoon = modelCatalog.firstWhere((m) => m.id == 'nara-mini-shoon');
      expect(shoon.installable, isTrue);
      expect(shoon.commercialUseAllowed, isTrue);
      expect(shoon.license, 'Apache-2.0');
      expect(shoon.sizeBytes, 173121142);
      expect(
        shoon.sha256,
        'e31d74e809b4129d976c261105a8f9faa7c4cf772738c66f34d0e9cd0e978ce4',
      );
      for (final id in [
        'nara-mini-thazin',
        'nara-mini-ko-banyar',
        'nara-mini-htet-myat',
      ]) {
        final spec = modelCatalog.firstWhere((m) => m.id == id);
        expect(spec.installable, isTrue, reason: id);
        expect(spec.commercialUseAllowed, isTrue, reason: id);
        expect(spec.license, 'Apache-2.0', reason: id);
        expect(spec.sha256, hasLength(64), reason: id);
      }
      final mms = modelCatalog.firstWhere((m) => m.id == 'mms-tts-mya');
      expect(mms.commercialUseAllowed, isFalse);
      expect(mms.installable, isFalse);
    });
  });

  group('aiVoiceBlocker', () {
    test('exact reasons in order', () {
      expect(
        aiVoiceBlocker(
          models: _FakeModels(true),
          runner: const UnavailableTtsRunner(),
          voice: NaraVoice.shoon,
          text: '  ',
        ),
        contains('Type the'),
      );
      expect(
        aiVoiceBlocker(
          models: _FakeModels(true),
          runner: const UnavailableTtsRunner(),
          voice: NaraVoice.thazin,
          text: 'မင်္ဂလာပါ',
        ),
        // Thazin is pinned now; installed fake + no runner.
        contains('not found'),
      );
      expect(
        aiVoiceBlocker(
          models: _FakeModels(false),
          runner: const UnavailableTtsRunner(),
          voice: NaraVoice.shoon,
          text: 'မင်္ဂလာပါ',
        ),
        contains('Install the Shoon'),
      );
      expect(
        aiVoiceBlocker(
          models: _FakeModels(true),
          runner: const UnavailableTtsRunner(),
          voice: NaraVoice.shoon,
          text: 'မင်္ဂလာပါ',
        ),
        contains('not found'),
      );
    });
  });

  group('ProcessTtsRunner + voice clip', () {
    test('runs sidecar with normalized text', () async {
      List<String>? seen;
      final runner = ProcessTtsRunner(
        executable: '/opt/tts',
        starter: (exe, args) async {
          seen = args;
          return _FakeHandle();
        },
      );
      final out = await runner.synthesize(
        modelPath: '/m/shoon.nara',
        voiceId: 'shoon',
        text: 'မင်္ဂလာပါ။',
        outputWavPath: '/o.wav',
      );
      expect(out, '/o.wav');
      expect(seen, contains('မင်္ဂလာပါ.'));
      expect(seen, contains('shoon'));
    });

    test('failure surfaces stderr, empty text refused', () async {
      final runner = ProcessTtsRunner(
        executable: '/opt/tts',
        starter: (exe, args) async => _FakeHandle(exit: 2, stderr: ['boom']),
      );
      await expectLater(
        runner.synthesize(
          modelPath: '/m',
          voiceId: 'shoon',
          text: 'hi',
          outputWavPath: '/o.wav',
        ),
        throwsStateError,
      );
      await expectLater(
        runner.synthesize(
          modelPath: '/m',
          voiceId: 'shoon',
          text: ' ',
          outputWavPath: '/o.wav',
        ),
        throwsArgumentError,
      );
    });

    test('voiceClipFromWav refuses unknown duration', () {
      expect(
        () => voiceClipFromWav(
          id: 'v1',
          wavPath: '/o.wav',
          durationSeconds: null,
          voiceLabel: 'Shoon',
        ),
        throwsArgumentError,
      );
      final clip = voiceClipFromWav(
        id: 'v1',
        wavPath: '/o.wav',
        durationSeconds: 2.5,
        voiceLabel: 'Shoon',
      );
      expect(clip.duration, 2.5);
      expect(clip.isDemo, isFalse);
    });
  });

  group('voiceFxFilter', () {
    test('default needs no processing', () {
      expect(voiceFxFilter(const VoiceFx()), isNull);
      expect(const VoiceFx().isDefault, isTrue);
    });
    test('speed only uses atempo, pitch untouched', () {
      expect(voiceFxFilter(const VoiceFx(speed: 1.5)), 'atempo=1.500');
      expect(voiceFxFilter(const VoiceFx(speed: 0.5)), 'atempo=0.500');
    });
    test('pitch +12st-equivalent math at +6: asetrate up, tempo restored', () {
      final f = voiceFxFilter(const VoiceFx(pitchSemitones: 6))!;
      // 24000 * sqrt(2) = 33941; compensation atempo = 1/sqrt(2).
      expect(f, 'asetrate=33941,aresample=24000,atempo=0.707');
    });
    test('pitch down + speed combined', () {
      final f = voiceFxFilter(const VoiceFx(speed: 2, pitchSemitones: -6))!;
      expect(f, contains('asetrate=16971'));
      expect(f, endsWith('atempo=2.000'));
    });
    test('out of range refused', () {
      expect(() => voiceFxFilter(const VoiceFx(speed: 3)), throwsArgumentError);
      expect(
        () => voiceFxFilter(const VoiceFx(pitchSemitones: 7)),
        throwsArgumentError,
      );
    });
    test('args plan shape', () {
      final args = voiceFxArgs(
        inputWavPath: 'in.wav',
        outputWavPath: 'out.wav',
        fx: const VoiceFx(speed: 1.25),
      );
      expect(args.first, 'ffmpeg');
      expect(args, contains('atempo=1.250'));
      expect(args.last, 'out.wav');
    });
  });

  group('english voice', () {
    test('catalog pins piper model + config + cmudict', () {
      for (final id in ['piper-en-ljspeech', 'piper-en-config', 'cmudict-en']) {
        final spec = modelCatalog.firstWhere((m) => m.id == id);
        expect(spec.installable, isTrue, reason: id);
        expect(spec.commercialUseAllowed, isTrue, reason: id);
      }
      expect(NaraVoice.englishLj.sampleRate, 22050);
      expect(NaraVoice.shoon.sampleRate, 24000);
    });
    test('ttsArgs carries config + dict for english', () {
      final args = ttsArgs(
        modelPath: 'en.onnx',
        voiceId: 'en-ljspeech',
        text: 'Hello world',
        outputWavPath: 'out.wav',
        configPath: 'en.onnx.json',
        dictPath: 'cmudict.dict',
      );
      expect(args, containsAllInOrder(['--config', 'en.onnx.json']));
      expect(args, containsAllInOrder(['--dict', 'cmudict.dict']));
    });
    test('pitch fx uses english sample rate', () {
      final f = voiceFxFilter(
        const VoiceFx(pitchSemitones: 6, sampleRate: 22050),
      )!;
      expect(f, contains('aresample=22050'));
    });
  });
}
