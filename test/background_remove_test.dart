import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/background_remove.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';

Clip _clip(String path) => Clip(
  id: 'c1',
  name: 'clip',
  sourcePath: path,
  sourceDuration: 10,
  trimStart: 1,
  trimEnd: 4,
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
  group('frameExtractionPlan', () {
    test('uses trim window and fps', () {
      final plan = frameExtractionPlan(
        _clip('/videos/a.mp4'),
        outputPattern: 'frames/frame_%06d.png',
      );
      final joined = plan.join(' ');
      expect(joined, contains('-ss 1 -to 4 -i /videos/a.mp4'));
      expect(joined, contains('fps=30'));
      expect(plan.last, 'frames/frame_%06d.png');
    });

    test('rejects demo clips and bad fps', () {
      expect(
        () => frameExtractionPlan(_clip('demo://a'), outputPattern: 'x'),
        throwsArgumentError,
      );
      expect(
        () => frameExtractionPlan(
          _clip('/videos/a.mp4'),
          outputPattern: 'x',
          fps: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('alphaCompositePlan', () {
    List<String> plan(BackgroundStyle style, {String colorHex = '00B140'}) =>
        alphaCompositePlan(
          _clip('/videos/a.mp4'),
          mattePattern: 'mattes/frame_%06d.png',
          style: style,
          outputPath: 'out',
          width: 720,
          height: 1280,
          colorHex: colorHex,
        );

    test('transparent uses alphamerge + ProRes 4444 alpha', () {
      final joined = plan(BackgroundStyle.transparent).join(' ');
      expect(joined, contains('alphamerge,format=yuva444p10le'));
      expect(joined, contains('prores_ks'));
    });

    test('blur composites over gblur background', () {
      final joined = plan(BackgroundStyle.blur).join(' ');
      expect(joined, contains('gblur=sigma=20'));
      expect(joined, contains('overlay=0:0'));
      expect(joined, contains('libx264'));
    });

    test('color composites over solid color source', () {
      final joined = plan(BackgroundStyle.color, colorHex: 'FF0000').join(' ');
      expect(joined, contains('color=c=0xFF0000:s=720x1280:r=30'));
    });

    test('rejects odd dimensions and bad hex', () {
      expect(
        () => alphaCompositePlan(
          _clip('/videos/a.mp4'),
          mattePattern: 'm',
          style: BackgroundStyle.color,
          outputPath: 'o',
          width: 721,
          height: 1280,
        ),
        throwsArgumentError,
      );
      expect(
        () => plan(BackgroundStyle.color, colorHex: 'red'),
        throwsArgumentError,
      );
    });
  });

  group('MattingRunner', () {
    test('unavailable runner refuses honestly', () async {
      const runner = UnavailableMattingRunner();
      expect(runner.isAvailable, isFalse);
      await expectLater(
        runner.matte(modelPath: 'm', inputDir: 'in', outputDir: 'out'),
        throwsStateError,
      );
    });

    test('process runner passes sidecar args and returns output dir', () async {
      late List<String> seenArgs;
      final runner = ProcessMattingRunner(
        executable: '/bin/matte',
        starter: (exe, args) async {
          seenArgs = args;
          return _FakeHandle();
        },
      );
      final out = await runner.matte(
        modelPath: 'u2netp.onnx',
        inputDir: 'frames',
        outputDir: 'mattes',
      );
      expect(out, 'mattes');
      expect(seenArgs, [
        '--model',
        'u2netp.onnx',
        '--input',
        'frames',
        '--output',
        'mattes',
      ]);
    });

    test('process runner surfaces sidecar failure', () async {
      final runner = ProcessMattingRunner(
        executable: '/bin/matte',
        starter: (exe, args) async =>
            _FakeHandle(exit: 1, stderr: const ['onnx error']),
      );
      await expectLater(
        runner.matte(modelPath: 'm', inputDir: 'in', outputDir: 'out'),
        throwsStateError,
      );
    });
  });

  group('backgroundRemoveBlocker', () {
    test('gating order: clips, demo, model, runner', () {
      const runner = UnavailableMattingRunner();
      expect(
        backgroundRemoveBlocker(
          models: _FakeModels(false),
          runner: runner,
          clips: const [],
        ),
        contains('Add a clip'),
      );
      expect(
        backgroundRemoveBlocker(
          models: _FakeModels(true),
          runner: runner,
          clips: [_clip('demo://a')],
        ),
        contains('Demo'),
      );
      expect(
        backgroundRemoveBlocker(
          models: _FakeModels(false),
          runner: runner,
          clips: [_clip('/videos/a.mp4')],
        ),
        contains('u2netp'),
      );
      expect(
        backgroundRemoveBlocker(
          models: _FakeModels(true),
          runner: runner,
          clips: [_clip('/videos/a.mp4')],
        ),
        runner.statusLabel,
      );
    });
  });
}
