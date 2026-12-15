/// Free keyframes (scale/position/opacity) + all four Nara voices
/// pinned — unit tests plus a real FFmpeg smoke.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/bridge_core_service.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/ffmpeg_tools.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/ui/preview_frame.dart';

Clip clip(String id, double dur) =>
    Clip(id: id, name: id, sourcePath: '/tmp/$id.mp4', sourceDuration: dur);

void main() {
  const core = LocalCoreService();

  group('keyframe interpolation', () {
    final ks = [
      Keyframe(time: 2, scale: 2, offsetX: 0.5, offsetY: -0.5, opacity: 0.5),
      Keyframe(time: 0),
      Keyframe(time: 4, scale: 1, opacity: 0),
    ];

    test('linear between points, holds outside, identity when empty', () {
      expect(keyframeAt(const [], 1).scale, 1);
      expect(keyframeAt(ks, -1).opacity, 1);
      final mid = keyframeAt(ks, 1);
      expect(mid.scale, closeTo(1.5, 1e-9));
      expect(mid.offsetX, closeTo(0.25, 1e-9));
      expect(mid.offsetY, closeTo(-0.25, 1e-9));
      expect(mid.opacity, closeTo(0.75, 1e-9));
      expect(keyframeAt(ks, 3).opacity, closeTo(0.25, 1e-9));
      expect(keyframeAt(ks, 99).opacity, 0);
    });

    test('values are clamped clean', () {
      final k = Keyframe(
        time: -1,
        scale: 99,
        offsetX: -5,
        offsetY: double.nan,
        opacity: 2,
      );
      expect(k.time, 0);
      expect(k.scale, 3);
      expect(k.offsetX, -1);
      expect(k.offsetY, 0);
      expect(k.opacity, 1);
    });

    test('split keeps boundary value on both halves', () {
      final parts = core.splitAt([clip('a', 4)..keyframes = ks], 2);
      expect(parts.length, 2);
      expect(parts[0].keyframes.last.time, 2);
      expect(parts[0].keyframes.last.scale, 2);
      expect(parts[1].keyframes.first.time, 0);
      expect(parts[1].keyframes.first.scale, 2);
      expect(parts[1].keyframes.last.time, 2);
      expect(parts[1].keyframes.last.opacity, 0);
      // Deep copy: editing one half does not touch the other.
      parts[0].keyframes.last.scale = 1;
      expect(parts[1].keyframes.first.scale, 2);
    });
  });

  group('keyframe export chain', () {
    test('scale/position/opacity expressions in plan', () {
      final c = clip('a', 4)
        ..keyframes = [
          Keyframe(time: 0),
          Keyframe(
            time: 2,
            scale: 2,
            offsetX: 0.25,
            offsetY: -0.5,
            opacity: 0.5,
          ),
        ];
      final plan = core.exportPlan(
        [c],
        const ExportSettings(width: 320, height: 240),
        '/tmp/out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains('pad=960:720'));
      expect(joined, contains('eval=frame'));
      expect(joined, contains('crop=320:240'));
      expect(joined, contains('geq='));
      expect(joined, contains(r'if(lt(t\,2)'));
    });

    test('identity / no keyframes emit no chain; constant opacity mixes', () {
      expect(keyframeFilterChain(clip('a', 4), 320, 240), '');
      final identity = clip('a', 4)..keyframes = [Keyframe(time: 0)];
      expect(keyframeFilterChain(identity, 320, 240), '');
      final constant = clip('a', 4)
        ..keyframes = [Keyframe(time: 0, opacity: 0.5)];
      expect(
        keyframeFilterChain(constant, 320, 240),
        'colorchannelmixer=rr=0.5:gg=0.5:bb=0.5,',
      );
    });

    test('bridge routes keyframed export/split Dart-side', () async {
      final gateway = BridgeCoreService.fallbackOnly();
      final c = clip('a', 4)
        ..keyframes = [Keyframe(time: 0), Keyframe(time: 2, scale: 2)];
      final plan = await gateway.exportPlan(
        [c],
        const ExportSettings(width: 320, height: 240),
        '/tmp/out.mp4',
      );
      expect(plan.join(' '), contains('eval=frame'));
      final parts = await gateway.splitAt([c], 2);
      expect(parts[1].keyframes.first.scale, 2);
    });
  });

  test('project round-trip keeps keyframes; old JSON loads empty', () {
    final project = MmCutProject(
      clips: [
        clip('a', 4)
          ..keyframes = [
            Keyframe(time: 0),
            Keyframe(
              time: 2,
              scale: 1.5,
              offsetX: 0.25,
              offsetY: -0.25,
              opacity: 0.5,
            ),
          ],
      ],
      cues: const [],
    );
    final decoded = MmCutProject.decode(project.encode());
    expect(decoded.clips.single.keyframes.length, 2);
    expect(decoded.clips.single.keyframes[1].scale, 1.5);
    expect(decoded.clips.single.keyframes[1].opacity, 0.5);
    final old = MmCutProject.decode(
      '{"app":"mm-cut","version":1,"clips":[{"id":"a","name":"A",'
      '"sourcePath":"/tmp/a.mp4","sourceDuration":4}],"cues":[]}',
    );
    expect(old.clips.single.keyframes, isEmpty);
  });

  testWidgets('preview applies keyframe transform + opacity + badge', (
    tester,
  ) async {
    final c = clip('a', 4)
      ..keyframes = [
        Keyframe(time: 0),
        Keyframe(time: 2, scale: 2, offsetX: 0.5, opacity: 0.5),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 200,
            child: PreviewFrame(clip: c, localTime: 2),
          ),
        ),
      ),
    );
    final translate = tester.widget<Transform>(
      find.byKey(const Key('preview-keyframe')),
    );
    expect(translate.transform.getTranslation().x, closeTo(100, 0.01));
    final zoom = tester.widget<Transform>(
      find.byKey(const Key('preview-zoom')),
    );
    expect(zoom.transform.getMaxScaleOnAxis(), closeTo(2, 0.01));
    expect(find.text('Keyframes 2'), findsOneWidget);
    expect(previewKeyframe(c, 1).opacity, closeTo(0.75, 1e-9));
  });

  test('all four Nara voices pinned + installable', () {
    final voices = modelCatalog
        .where((m) => m.id.startsWith('nara-mini-'))
        .toList();
    expect(voices.length, 4);
    expect(voices.every((m) => m.installable), isTrue);
    expect(voices.every((m) => m.license == 'Apache-2.0'), isTrue);
    expect(voices.every((m) => (m.sha256 ?? '').length == 64), isTrue);
  });

  group('real FFmpeg smoke', () {
    final locator = FfmpegLocator();
    final ffmpeg = locator.locate('ffmpeg');
    final ffprobe = locator.locate('ffprobe');

    test(
      'keyframed scale/position/opacity export dims over time',
      () async {
        final temp = await Directory.systemTemp.createTemp('mmcut-kf');
        addTearDown(() => temp.delete(recursive: true));
        final input = '${temp.path}/input.mp4';
        final gen = await Process.run(ffmpeg!, [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'color=c=white:s=320x240:r=30:d=2',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:duration=2',
          '-map',
          '0:v',
          '-map',
          '1:a',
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

        final source =
            Clip(id: 'a', name: 'A', sourcePath: input, sourceDuration: 2)
              ..keyframes = [
                Keyframe(time: 0),
                Keyframe(
                  time: 2,
                  scale: 2,
                  offsetX: 0.25,
                  offsetY: 0.25,
                  opacity: 0.25,
                ),
              ];
        final output = '${temp.path}/export.mp4';
        final plan = core.exportPlan(
          [source],
          const ExportSettings(width: 320, height: 240, fps: 30),
          output,
        );
        final events = await ProcessFfmpegExportExecutor()
            .run(plan, totalDurationSeconds: 2)
            .toList();
        expect(
          events.last.state,
          ExportState.completed,
          reason: events.map((e) => e.message).join('\n'),
        );
        final probeRun = await Process.run(ffprobe!, ffprobeArgs(output));
        final info = parseFfprobeJson(probeRun.stdout as String)!;
        expect(info.width, 320);
        expect(info.height, 240);
        expect(info.durationSeconds, closeTo(2, 0.3));

        Future<double> yavgAt(int frame) async {
          final run = await Process.run(ffmpeg, [
            '-v',
            'info',
            '-i',
            output,
            '-vf',
            "select='eq(n\\,$frame)',signalstats,metadata=print",
            '-f',
            'null',
            '-',
          ]);
          final match = RegExp(
            r'YAVG=([0-9.]+)',
          ).firstMatch(run.stderr as String);
          return double.parse(match!.group(1)!);
        }

        final first = await yavgAt(0);
        final last = await yavgAt(55);
        // White at opacity 1 -> ~235; at ~0.28 opacity over black
        // the frame must be much darker.
        expect(first, greaterThan(200));
        expect(last, lessThan(first * 0.6));
      },
      skip: (ffmpeg == null || ffprobe == null)
          ? 'ffmpeg/ffprobe not installed on this machine'
          : false,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
