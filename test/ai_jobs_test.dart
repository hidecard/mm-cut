import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/ai_jobs.dart';
import 'package:mm_cut/core/auto_caption.dart';
import 'package:mm_cut/core/background_remove.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';

class FakeHandle implements ProcessHandle {
  FakeHandle(this.exit, {this.stderr = const []});
  final int exit;
  final List<String> stderr;
  bool killed = false;
  @override
  Stream<String> get stdoutLines => const Stream.empty();
  @override
  Stream<String> get stderrLines => Stream.fromIterable(stderr);
  @override
  Future<int> get exitCode async => exit;
  @override
  bool kill() {
    killed = true;
    return true;
  }
}

class RecordingStarter {
  RecordingStarter({this.exitFor});
  final int Function(String exe, List<String> args)? exitFor;
  final calls = <(String, List<String>)>[];
  Future<ProcessHandle> call(String exe, List<String> args) async {
    calls.add((exe, List.of(args)));
    final exit = exitFor?.call(exe, args) ?? 0;
    return FakeHandle(exit, stderr: exit == 0 ? const [] : const ['boom']);
  }
}

class FakeMatting implements MattingRunner {
  String? inputDir;
  String? outputDir;
  @override
  bool get isAvailable => true;
  @override
  String get statusLabel => 'fake matting';
  @override
  Future<String> matte({
    required String modelPath,
    required String inputDir,
    required String outputDir,
    void Function(String stage)? onProgress,
  }) async {
    this.inputDir = inputDir;
    this.outputDir = outputDir;
    onProgress?.call('matting');
    return outputDir;
  }
}

class FakeWhisper implements WhisperRunner {
  String? wavPath;
  @override
  bool get isAvailable => true;
  @override
  String get statusLabel => 'fake whisper';
  @override
  Future<List<CaptionCue>> transcribe({
    required String modelPath,
    required String wavPath,
    required CaptionLanguage language,
    void Function(String stage)? onProgress,
  }) async {
    this.wavPath = wavPath;
    return [CaptionCue(id: 'a', start: 0, end: 1, text: 'hello')];
  }
}

Clip realClip() => Clip(
  id: 'c1',
  name: 'clip',
  sourcePath: '/tmp/in.mp4',
  sourceDuration: 10,
  trimStart: 1,
  trimEnd: 4,
);

void main() {
  group('BackgroundRemoveJob', () {
    test('extract -> matte -> composite -> verified output', () async {
      final starter = RecordingStarter();
      final matting = FakeMatting();
      final dirs = <String>[];
      final job = BackgroundRemoveJob(
        ffmpegPath: '/usr/bin/ffmpeg',
        starter: starter.call,
        matting: matting,
        workDir: '/work',
        outputDir: '/out',
        ensureDir: (p) async => dirs.add(p),
        fileSize: (_) async => 1234,
      );
      final stages = <String>[];
      final out = await job.run(
        clip: realClip(),
        modelPath: '/models/u2netp.onnx',
        style: BackgroundStyle.blur,
        width: 720,
        height: 1280,
        onProgress: (p) => stages.add(p.stage),
      );
      expect(out, startsWith('/out/mm-cut-bg-removed-'));
      expect(out, endsWith('.mp4'));
      expect(starter.calls.length, 2);
      // Stage 1: frame extraction into the frames dir.
      expect(starter.calls[0].$2.join(' '), contains('frame_%06d.png'));
      expect(starter.calls[0].$2, contains('/tmp/in.mp4'));
      // Matting got the same frames dir and a mattes dir.
      expect(matting.inputDir, contains('/work/frames-'));
      expect(matting.outputDir, contains('/work/mattes-'));
      // Stage 3: composite reads mattes, writes output.
      expect(starter.calls[1].$2.join(' '), contains('gblur'));
      expect(starter.calls[1].$2.last, out);
      expect(dirs.length, 3);
      expect(stages.first, contains('Extracting'));
      expect(stages.last, contains('removed'));
    });

    test('transparent style writes .mov ProRes', () async {
      final starter = RecordingStarter();
      final job = BackgroundRemoveJob(
        ffmpegPath: 'ffmpeg',
        starter: starter.call,
        matting: FakeMatting(),
        workDir: '/work',
        outputDir: '/out',
        fileSize: (_) async => 10,
      );
      final out = await job.run(
        clip: realClip(),
        modelPath: 'm',
        style: BackgroundStyle.transparent,
        width: 720,
        height: 1280,
      );
      expect(out, endsWith('.mov'));
      expect(starter.calls[1].$2.join(' '), contains('prores_ks'));
    });

    test('missing ffmpeg / demo clip refuse honestly', () async {
      final job = BackgroundRemoveJob(
        ffmpegPath: null,
        starter: RecordingStarter().call,
        matting: FakeMatting(),
        workDir: '/work',
        outputDir: '/out',
      );
      expect(job.isAvailable, isFalse);
      await expectLater(
        job.run(
          clip: realClip(),
          modelPath: 'm',
          style: BackgroundStyle.blur,
          width: 720,
          height: 1280,
        ),
        throwsStateError,
      );
      final job2 = BackgroundRemoveJob(
        ffmpegPath: 'ffmpeg',
        starter: RecordingStarter().call,
        matting: FakeMatting(),
        workDir: '/work',
        outputDir: '/out',
        fileSize: (_) async => 1,
      );
      await expectLater(
        job2.run(
          clip: Clip(
            id: 'd',
            name: 'demo',
            sourcePath: 'demo://x',
            sourceDuration: 5,
          ),
          modelPath: 'm',
          style: BackgroundStyle.blur,
          width: 720,
          height: 1280,
        ),
        throwsStateError,
      );
    });

    test('ffmpeg failure surfaces stderr, no fake output', () async {
      final starter = RecordingStarter(exitFor: (_, _) => 1);
      final job = BackgroundRemoveJob(
        ffmpegPath: 'ffmpeg',
        starter: starter.call,
        matting: FakeMatting(),
        workDir: '/work',
        outputDir: '/out',
        fileSize: (_) async => 100,
      );
      await expectLater(
        job.run(
          clip: realClip(),
          modelPath: 'm',
          style: BackgroundStyle.color,
          width: 720,
          height: 1280,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('boom'),
          ),
        ),
      );
    });

    test('empty composite output is a failure', () async {
      final job = BackgroundRemoveJob(
        ffmpegPath: 'ffmpeg',
        starter: RecordingStarter().call,
        matting: FakeMatting(),
        workDir: '/work',
        outputDir: '/out',
        fileSize: (_) async => 0,
      );
      await expectLater(
        job.run(
          clip: realClip(),
          modelPath: 'm',
          style: BackgroundStyle.blur,
          width: 720,
          height: 1280,
        ),
        throwsStateError,
      );
    });

    test('blocker requires model + runner + ffmpeg', () {
      final models = LocalModelManager(
        downloader: const UnavailableModelDownloader(),
        storage: InMemoryModelStorage(),
      );
      final noFfmpeg = BackgroundRemoveJob(
        ffmpegPath: null,
        starter: RecordingStarter().call,
        matting: FakeMatting(),
        workDir: '/work',
        outputDir: '/out',
      );
      // Model not installed wins first.
      expect(
        noFfmpeg.blocker(models: models, clips: [realClip()]),
        contains('Install'),
      );
    });
  });

  group('AutoCaptionJob', () {
    test('extracts WAV with ffmpeg before whisper', () async {
      final starter = RecordingStarter();
      final whisper = FakeWhisper();
      final job = AutoCaptionJob(
        ffmpegPath: '/usr/bin/ffmpeg',
        starter: starter.call,
        whisper: whisper,
        wavPath: '/tmp/mm-cut-caption-audio.wav',
        fileSize: (_) async => 999,
      );
      final cues = await job.run(
        clips: [realClip()],
        modelPath: '/models/ggml-base.bin',
        language: CaptionLanguage.burmese,
        modelId: 'whisper-base',
      );
      expect(cues.single.text, 'hello');
      expect(starter.calls.length, 1);
      expect(starter.calls.single.$2.join(' '), contains('aresample=16000'));
      expect(starter.calls.single.$2.last, '/tmp/mm-cut-caption-audio.wav');
      expect(whisper.wavPath, '/tmp/mm-cut-caption-audio.wav');
    });

    test('missing ffmpeg refuses; empty wav refuses', () async {
      final noFfmpeg = AutoCaptionJob(
        ffmpegPath: null,
        starter: RecordingStarter().call,
        whisper: FakeWhisper(),
        wavPath: '/tmp/a.wav',
      );
      await expectLater(
        noFfmpeg.run(
          clips: [realClip()],
          modelPath: 'm',
          language: CaptionLanguage.auto,
        ),
        throwsStateError,
      );
      final emptyWav = AutoCaptionJob(
        ffmpegPath: 'ffmpeg',
        starter: RecordingStarter().call,
        whisper: FakeWhisper(),
        wavPath: '/tmp/a.wav',
        fileSize: (_) async => 0,
      );
      await expectLater(
        emptyWav.run(
          clips: [realClip()],
          modelPath: 'm',
          language: CaptionLanguage.auto,
        ),
        throwsStateError,
      );
    });
  });
}
