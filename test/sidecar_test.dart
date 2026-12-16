import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/ai_voice.dart';
import 'package:mm_cut/core/auto_caption.dart';
import 'package:mm_cut/core/background_remove.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/sha256.dart';
import 'package:mm_cut/core/sidecar.dart';
import 'package:mm_cut/core/sidecar_io.dart';
import 'package:mm_cut/core/ffmpeg_tools.dart';

SidecarLocator _locator(Set<String> existing, {Map<String, String>? env}) =>
    SidecarLocator(
      environment: env ?? const {},
      executableDir: '/app',
      isWindows: false,
      fileExists: existing.contains,
    );

class _FakeDownloader implements ModelDownloader {
  _FakeDownloader(this.payload);
  final List<int> payload;

  @override
  Stream<List<int>> download(Uri url) async* {
    yield payload;
  }
}

Future<LocalModelManager> _installedWhisperManager() async {
  final payload = utf8.encode('ggml-fixture');
  final manager = LocalModelManager(
    downloader: _FakeDownloader(payload),
    storage: InMemoryModelStorage(),
    catalog: [
      ModelSpec(
        id: 'whisper-burmese-base-q5',
        job: AiJobKind.autoCaption,
        displayName: 'fixture',
        fileName: 'ggml-burmese-base-q5_0.bin',
        approxSizeMb: 55,
        license: 'MIT',
        commercialUseAllowed: true,
        downloadUrl: 'https://example.invalid/ggml-base.bin',
        sha256: sha256Hex(payload),
        sizeBytes: payload.length,
      ),
    ],
  );
  await manager.install('whisper-burmese-base-q5');
  return manager;
}

Clip _realClip() => Clip(
  id: 'c1',
  name: 'real',
  sourcePath: '/tmp/real.mp4',
  sourceDuration: 10,
);

void main() {
  _androidAndEncoderTests();
  group('sidecarCandidatePaths', () {
    test('unified order: user, env, sidecar dir, bundled, PATH', () {
      final paths = sidecarCandidatePaths(
        tool: SidecarTool.whisperCli,
        isWindows: false,
        userPath: '/u/whisper-cli',
        envPath: '/e/whisper-cli',
        sidecarDir: '/tools',
        executableDir: '/app',
        pathEnv: '/usr/bin',
      );
      expect(paths.first, '/u/whisper-cli');
      expect(paths[1], '/e/whisper-cli');
      expect(paths, contains('/tools/whisper-cli'));
      expect(paths, contains('/app/sidecars/whisper-cli'));
      expect(paths, contains('/app/sidecars/whisper-cpp')); // alias
      expect(paths.last, '/usr/bin/whisper-cpp');
    });

    test('ffmpeg keeps legacy ffmpeg/ subdir, windows .exe', () {
      final paths = sidecarCandidatePaths(
        tool: SidecarTool.ffmpeg,
        isWindows: true,
        executableDir: r'C:\MmCut',
      );
      expect(paths, [
        r'C:\MmCut\sidecars\ffmpeg.exe',
        r'C:\MmCut\ffmpeg\ffmpeg.exe',
        r'C:\MmCut\ffmpeg.exe',
      ]);
    });
  });

  group('SidecarLocator + runner gating transitions', () {
    test('missing sidecar: honest unavailable naming the env var', () {
      final locator = _locator({});
      final whisper = createWhisperRunner(locator);
      expect(whisper.isAvailable, isFalse);
      expect(whisper.statusLabel, contains('MM_CUT_WHISPER_CLI'));
      expect(
        createMattingRunner(locator).statusLabel,
        contains('MM_CUT_MATTING_RUNNER'),
      );
      expect(
        createTtsRunner(locator).statusLabel,
        contains('MM_CUT_TTS_RUNNER'),
      );
    });

    test('bundled sidecar present: runner enables automatically', () async {
      final locator = _locator({'/app/sidecars/whisper-cli'});
      final whisper = createWhisperRunner(locator);
      expect(whisper.isAvailable, isTrue);
      expect(whisper.statusLabel, contains('/app/sidecars/whisper-cli'));

      // Blocker clears once model installed + sidecar located.
      final manager = await _installedWhisperManager();
      expect(
        autoCaptionBlocker(
          models: manager,
          runner: whisper,
          clips: [_realClip()],
          modelId: 'whisper-burmese-base-q5',
        ),
        isNull,
      );
      // Same setup without the sidecar stays blocked with the reason.
      final blocked = autoCaptionBlocker(
        models: manager,
        runner: createWhisperRunner(_locator({})),
        clips: [_realClip()],
        modelId: 'whisper-burmese-base-q5',
      );
      expect(blocked, contains('MM_CUT_WHISPER_CLI'));
    });

    test('env override and MM_CUT_SIDECAR_DIR are honored', () {
      final byEnv = _locator(
        {'/opt/wc'},
        env: const {'MM_CUT_WHISPER_CLI': '/opt/wc'},
      );
      expect(byEnv.locate(SidecarTool.whisperCli), '/opt/wc');

      final byDir = _locator(
        {'/tools/mm-cut-tts', '/tools/mm-cut-matting'},
        env: const {'MM_CUT_SIDECAR_DIR': '/tools'},
      );
      expect(createTtsRunner(byDir).isAvailable, isTrue);
      expect(createMattingRunner(byDir).isAvailable, isTrue);
      expect(createWhisperRunner(byDir).isAvailable, isFalse);
    });

    test('matting/tts blockers clear with sidecar + installed model', () async {
      // Reuse the whisper fixture manager shape for u2netp/shoon ids.
      Future<LocalModelManager> managerFor(String id, AiJobKind job) async {
        final payload = utf8.encode('fixture-$id');
        final manager = LocalModelManager(
          downloader: _FakeDownloader(payload),
          storage: InMemoryModelStorage(),
          catalog: [
            ModelSpec(
              id: id,
              job: job,
              displayName: id,
              fileName: '$id.bin',
              approxSizeMb: 5,
              license: 'MIT',
              commercialUseAllowed: true,
              downloadUrl: 'https://example.invalid/$id.bin',
              sha256: sha256Hex(payload),
              sizeBytes: payload.length,
            ),
          ],
        );
        await manager.install(id);
        return manager;
      }

      final locator = _locator({
        '/app/sidecars/mm-cut-matting',
        '/app/sidecars/mm-cut-tts',
      });
      expect(
        backgroundRemoveBlocker(
          models: await managerFor('u2netp', AiJobKind.backgroundRemove),
          runner: createMattingRunner(locator),
          clips: [_realClip()],
        ),
        isNull,
      );
      // aiVoiceBlocker reads the real catalog for installable state;
      // Shoon is pinned there, and the fixture manager reports it
      // installed under the same id.
      expect(
        aiVoiceBlocker(
          models: await managerFor('nara-mini-shoon', AiJobKind.aiVoice),
          runner: createTtsRunner(locator),
          voice: NaraVoice.shoon,
          text: 'မင်္ဂလာပါ',
        ),
        isNull,
      );
    });
  });

  _realWhisperSmoke();

  group('thumbnail provider', () {
    test('demo clip and missing ffmpeg give honest null', () async {
      final provider = FfmpegThumbnailProvider(locator: _locator({}));
      expect(provider.isAvailable, isFalse);
      expect(await provider.thumbnailFor(_realClip()), isNull);
      final demo = Clip(
        id: 'd',
        name: 'demo',
        sourcePath: 'demo://x',
        sourceDuration: 5,
      );
      final withFfmpeg = FfmpegThumbnailProvider(
        locator: _locator({'/app/sidecars/ffmpeg'}),
      );
      expect(await withFfmpeg.thumbnailFor(demo), isNull);
      expect(await withFfmpeg.waveformFor(demo), isNull);
    });

    test('extracted bytes are returned and cached', () async {
      final tmp = await Directory.systemTemp.createTemp('mmcut-thumb');
      addTearDown(() => tmp.delete(recursive: true));
      var extractions = 0;
      final extractor = _CountingExtractor(() async {
        extractions++;
        final file = File('${tmp.path}/thumb.jpg');
        await file.writeAsBytes([1, 2, 3]);
        return file.path;
      });
      final provider = FfmpegThumbnailProvider(
        locator: _locator({'/app/sidecars/ffmpeg'}),
        extractor: extractor,
        cacheDirPath: tmp.path,
      );
      expect(await provider.thumbnailFor(_realClip()), [1, 2, 3]);
      expect(await provider.thumbnailFor(_realClip()), [1, 2, 3]);
      expect(extractions, 1); // second call served from cache
    });
  });
}

class _CountingExtractor extends FfmpegThumbnailExtractor {
  _CountingExtractor(this._produce);
  final Future<String?> Function() _produce;

  @override
  Future<String?> extractThumbnail({
    required String inputPath,
    required double atSeconds,
    required String outputPath,
    int width = 320,
  }) => _produce();
}

// Real sidecar smoke test, opt-in via environment so CI without the
// binary/model skips honestly:
//   MM_CUT_WHISPER_CLI=<whisper-cli> MM_CUT_TEST_WHISPER_MODEL=<ggml-base.bin>
//   MM_CUT_TEST_WAV=<16kHz mono wav> flutter test test/sidecar_test.dart
void _realWhisperSmoke() {
  final env = Platform.environment;
  final model = env['MM_CUT_TEST_WHISPER_MODEL'];
  final wav = env['MM_CUT_TEST_WAV'];
  test(
    'real whisper-cli sidecar transcribes through the locator',
    () async {
      final runner = createWhisperRunner(SidecarLocator());
      expect(runner.isAvailable, isTrue, reason: runner.statusLabel);
      final cues = await runner.transcribe(
        modelPath: model!,
        wavPath: wav!,
        language: CaptionLanguage.english,
      );
      expect(cues, isNotEmpty);
      expect(cues.first.text.trim(), isNotEmpty);
    },
    skip: (model == null || wav == null || env['MM_CUT_WHISPER_CLI'] == null)
        ? 'set MM_CUT_WHISPER_CLI + MM_CUT_TEST_WHISPER_MODEL + MM_CUT_TEST_WAV'
        : false,
  );
}

void _androidAndEncoderTests() {
  group('Android jniLibs sidecars + LGPL encoder switch', () {
    test('nativeLibraryDir candidate uses lib*.so name', () {
      final c = sidecarCandidatePaths(
        tool: SidecarTool.whisperCli,
        isWindows: false,
        nativeLibraryDir: '/data/app/x/lib/arm64',
      );
      expect(c, contains('/data/app/x/lib/arm64/libwhisper_cli.so'));
      expect(SidecarTool.mattingRunner.androidLibName, 'libmm_cut_matting.so');
      expect(SidecarTool.ffmpeg.androidLibName, 'libffmpeg.so');
    });
    test('locator finds Android sidecar in nativeLibraryDir', () {
      final loc = SidecarLocator(
        environment: const {},
        executableDir: '/none',
        isWindows: false,
        nativeLibraryDir: '/lib/arm64',
        fileExists: (p) => p == '/lib/arm64/libmm_cut_tts.so',
      );
      expect(loc.locate(SidecarTool.ttsRunner), '/lib/arm64/libmm_cut_tts.so');
    });
    test('encoder parse + adapt: lgpl build falls back', () {
      const out =
          'Encoders:\n V..... libopenh264  x\n V..... mpeg4  y\n A..... aac  z\n';
      final enc = parseFfmpegEncoders(out);
      expect(enc, containsAll(['libopenh264', 'mpeg4', 'aac']));
      expect(adaptArgsForEncoders(['-c:v', 'libx264'], enc), [
        '-c:v',
        'libopenh264',
      ]);
      expect(adaptArgsForEncoders(['-c:v', 'libx264'], {'mpeg4'}), [
        '-c:v',
        'mpeg4',
      ]);
      expect(adaptArgsForEncoders(['-c:v', 'libx264'], {'libx264'}), [
        '-c:v',
        'libx264',
      ]);
    });
    test('filter adapt: android LGPL drops drawtext/subtitles', () {
      const out =
          'Filters:\n .. scale V->V x\n .S xfade VV->V y\n'
          ' T. drawtext V->V z\n';
      expect(parseFfmpegFilters(out), containsAll(['scale', 'xfade']));
      final r = adaptArgsForFilters(
        [
          '-filter_complex',
          "[0:v]scale=720:1280,drawtext=text='a\\,b':x=1,format=yuv420p[v0];"
              "[v0]subtitles=filename='c.srt':force_style='FontSize=20'[vout]",
          '-map',
          '[vout]',
        ],
        {'scale', 'format', 'xfade'},
      );
      expect(r.dropped, {'drawtext', 'subtitles'});
      expect(
        r.args[1],
        '[0:v]scale=720:1280,format=yuv420p[v0];[v0]null[vout]',
      );
      // Present filters: unchanged.
      final ok = adaptArgsForFilters(
        ['-vf', 'drawtext=text=x'],
        {'drawtext', 'subtitles'},
      );
      expect(ok.dropped, isEmpty);
      expect(ok.args, ['-vf', 'drawtext=text=x']);
    });
  });
}
