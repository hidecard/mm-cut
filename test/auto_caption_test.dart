import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/auto_caption.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';

Clip _clip(String id, String path, double dur, double start, double end) =>
    Clip(
      id: id,
      name: id,
      sourcePath: path,
      sourceDuration: dur,
      trimStart: start,
      trimEnd: end,
    );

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

class _FakeRunner implements WhisperRunner {
  @override
  bool get isAvailable => true;

  @override
  String get statusLabel => 'fake runner';

  @override
  Future<List<CaptionCue>> transcribe({
    required String modelPath,
    required String wavPath,
    required CaptionLanguage language,
    void Function(String stage)? onProgress,
  }) async => [CaptionCue(id: 'auto-1', start: 0, end: 2, text: 'Hello')];
}

LocalModelManager _manager() => LocalModelManager(
  downloader: const UnavailableModelDownloader(),
  storage: InMemoryModelStorage(),
);

void main() {
  group('audio extraction plan', () {
    test('16 kHz mono WAV with per-clip trims and concat', () {
      final plan = audioExtractionPlan([
        _clip('a', '/tmp/a.mp4', 20, 2, 10),
        _clip('b', '/tmp/b.mp4', 30, 0, 5.5),
      ], '/tmp/out.wav');
      final joined = plan.join(' ');
      expect(joined, contains('-i /tmp/a.mp4 -i /tmp/b.mp4'));
      expect(joined, contains('atrim=start=2:end=10'));
      expect(joined, contains('atrim=start=0:end=5.5'));
      expect(joined, contains('concat=n=2:v=0:a=1'));
      expect(joined, contains('-ac 1 -ar 16000 -c:a pcm_s16le /tmp/out.wav'));
    });

    test('empty timeline is rejected', () {
      expect(
        () => audioExtractionPlan([], '/tmp/out.wav'),
        throwsArgumentError,
      );
    });
  });

  group('whisper args + JSON parsing', () {
    test('args carry model, language code and JSON output', () {
      final args = whisperArgs(
        modelPath: 'models/whisper-base/ggml-base.bin',
        wavPath: '/tmp/out.wav',
        outputBasePath: '/tmp/transcript',
        language: CaptionLanguage.burmese,
      );
      expect(args, [
        '-m',
        'models/whisper-base/ggml-base.bin',
        '-f',
        '/tmp/out.wav',
        '-l',
        'my',
        '-ojf',
        '-of',
        '/tmp/transcript',
        '-np',
      ]);
      expect(CaptionLanguage.auto.code, 'auto');
      expect(CaptionLanguage.english.code, 'en');
    });

    test('parses real whisper.cpp JSON shape, drops empty segments', () {
      const json = '''
{"transcription":[
  {"timestamps":{"from":"00:00:00,000","to":"00:00:02,400"},
   "offsets":{"from":0,"to":2400},"text":" Hello world."},
  {"offsets":{"from":2400,"to":4000},"text":"  "},
  {"offsets":{"from":4000,"to":6500},"text":" Second line."}
]}''';
      final cues = parseWhisperJson(json);
      expect(cues.length, 2);
      expect(cues[0].start, 0);
      expect(cues[0].end, 2.4);
      expect(cues[0].text, 'Hello world.');
      expect(cues[1].start, 4.0);
      expect(cues[1].text, 'Second line.');
    });

    test('garbage output is an error, never invented cues', () {
      expect(() => parseWhisperJson('not json'), throwsFormatException);
      expect(() => parseWhisperJson('{}'), throwsFormatException);
      expect(parseWhisperJson('{"transcription":[]}'), isEmpty);
    });
  });

  group('job gating', () {
    final realClip = [_clip('a', '/tmp/a.mp4', 20, 0, 10)];

    test('demo clips block with a clear reason', () {
      final blocker = autoCaptionBlocker(
        models: _manager(),
        runner: _FakeRunner(),
        clips: [_clip('d', 'demo://intro', 12, 0, 12)],
      );
      expect(blocker, contains('Demo clips'));
    });

    test('model not installed blocks before runner check', () {
      final blocker = autoCaptionBlocker(
        models: _manager(),
        runner: const UnavailableWhisperRunner(),
        clips: realClip,
      );
      expect(blocker, contains('Install the caption model'));
    });

    test('unavailable runner refuses honestly', () async {
      const runner = UnavailableWhisperRunner();
      expect(runner.isAvailable, isFalse);
      await expectLater(
        runner.transcribe(
          modelPath: 'm.bin',
          wavPath: 'a.wav',
          language: CaptionLanguage.auto,
        ),
        throwsStateError,
      );
    });
  });

  group('ProcessWhisperRunner', () {
    test('runs whisper-cli and parses its JSON file', () async {
      String? seenExe;
      List<String>? seenArgs;
      final runner = ProcessWhisperRunner(
        executable: '/opt/whisper/whisper-cli',
        starter: (exe, args) async {
          seenExe = exe;
          seenArgs = args;
          return _FakeHandle();
        },
        readTextFile: (path) async {
          expect(path, '/tmp/transcript.json');
          return '{"transcription":[{"offsets":{"from":0,"to":1000},'
              '"text":" Hi."}]}';
        },
        tempWavPath: '/tmp/out.wav',
        tempOutputBasePath: '/tmp/transcript',
      );
      final cues = await runner.transcribe(
        modelPath: 'models/whisper-base/ggml-base.bin',
        wavPath: '/tmp/out.wav',
        language: CaptionLanguage.english,
      );
      expect(seenExe, '/opt/whisper/whisper-cli');
      expect(seenArgs, contains('en'));
      expect(cues.single.text, 'Hi.');
    });

    test('non-zero exit surfaces stderr, no cues invented', () async {
      final runner = ProcessWhisperRunner(
        executable: 'whisper-cli',
        starter: (exe, args) async =>
            _FakeHandle(exit: 1, stderr: ['failed to load model']),
        readTextFile: (path) async => '{}',
        tempWavPath: '/tmp/out.wav',
        tempOutputBasePath: '/tmp/transcript',
      );
      await expectLater(
        runner.transcribe(
          modelPath: 'm.bin',
          wavPath: 'a.wav',
          language: CaptionLanguage.auto,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('failed to load model'),
          ),
        ),
      );
    });
  });
}
