/// Real-FFmpeg smoke for the AI job orchestration: lavfi clip →
/// frame extraction → (fake) matting that copies frames as mattes →
/// blur composite → verified MP4. And caption WAV extraction with a
/// fake whisper that checks the WAV really exists. The matting/whisper
/// inference itself is NOT smoked here (sidecar builds prove that);
/// this proves the in-app pipeline wiring with real FFmpeg.
/// Skipped honestly when ffmpeg is not installed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/ai_jobs.dart';
import 'package:mm_cut/core/auto_caption.dart';
import 'package:mm_cut/core/background_remove.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/models.dart';

class CopyMatting implements MattingRunner {
  @override
  bool get isAvailable => true;
  @override
  String get statusLabel => 'copy matting (smoke)';
  @override
  Future<String> matte({
    required String modelPath,
    required String inputDir,
    required String outputDir,
    void Function(String stage)? onProgress,
  }) async {
    var count = 0;
    await for (final entity in Directory(inputDir).list()) {
      if (entity is File && entity.path.endsWith('.png')) {
        final name = entity.path.split('/').last;
        await entity.copy('$outputDir/$name');
        count++;
      }
    }
    if (count == 0) throw StateError('No frames extracted to matte.');
    return outputDir;
  }
}

class WavCheckingWhisper implements WhisperRunner {
  int wavBytes = 0;
  @override
  bool get isAvailable => true;
  @override
  String get statusLabel => 'wav-check whisper (smoke)';
  @override
  Future<List<CaptionCue>> transcribe({
    required String modelPath,
    required String wavPath,
    required CaptionLanguage language,
    void Function(String stage)? onProgress,
  }) async {
    wavBytes = await File(wavPath).length();
    return [CaptionCue(id: 's', start: 0, end: 1, text: 'smoke')];
  }
}

void main() {
  final ffmpeg = FfmpegLocator().locate('ffmpeg');

  test(
    'real pipeline: extract -> matte -> blur composite -> mp4',
    () async {
      final temp = await Directory.systemTemp.createTemp('mmcut-bg-smoke');
      addTearDown(() => temp.delete(recursive: true));
      final input = '${temp.path}/input.mp4';
      final gen = await Process.run(ffmpeg!, [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'testsrc2=size=320x240:rate=30:duration=2',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        input,
      ]);
      expect(gen.exitCode, 0, reason: '${gen.stderr}');

      final job = BackgroundRemoveJob(
        ffmpegPath: ffmpeg,
        starter: ioProcessStarter,
        matting: CopyMatting(),
        workDir: '${temp.path}/work',
        outputDir: '${temp.path}/out',
        ensureDir: (p) => Directory(p).create(recursive: true).then((_) {}),
        fileSize: (p) async => await File(p).exists() ? File(p).length() : 0,
      );
      final out = await job.run(
        clip: Clip(
          id: 'c',
          name: 'smoke',
          sourcePath: input,
          sourceDuration: 2,
        ),
        modelPath: 'unused-in-smoke',
        style: BackgroundStyle.blur,
        width: 320,
        height: 240,
      );
      expect(await File(out).length(), greaterThan(0));
    },
    skip: ffmpeg == null ? 'ffmpeg not installed' : false,
  );

  test(
    'real caption extraction writes a 16kHz wav before whisper',
    () async {
      final temp = await Directory.systemTemp.createTemp('mmcut-cap-smoke');
      addTearDown(() => temp.delete(recursive: true));
      final input = '${temp.path}/input.mp4';
      final gen = await Process.run(ffmpeg!, [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=2',
        '-f',
        'lavfi',
        '-i',
        'color=size=320x240:rate=30:duration=2',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        '-c:a',
        'aac',
        '-shortest',
        input,
      ]);
      expect(gen.exitCode, 0, reason: '${gen.stderr}');
      final whisper = WavCheckingWhisper();
      final job = AutoCaptionJob(
        ffmpegPath: ffmpeg,
        starter: ioProcessStarter,
        whisper: whisper,
        wavPath: '${temp.path}/audio.wav',
        ensureDir: (p) => Directory(p).create(recursive: true).then((_) {}),
        fileSize: (p) async => await File(p).exists() ? File(p).length() : 0,
      );
      final cues = await job.run(
        clips: [
          Clip(id: 'c', name: 'smoke', sourcePath: input, sourceDuration: 2),
        ],
        modelPath: 'unused-in-smoke',
        language: CaptionLanguage.english,
        modelId: 'whisper-base',
      );
      expect(cues.single.text, 'smoke');
      // 2s of 16kHz mono s16 = 64,000 bytes + WAV header.
      expect(whisper.wavBytes, greaterThan(60000));
    },
    skip: ffmpeg == null ? 'ffmpeg not installed' : false,
  );
}
