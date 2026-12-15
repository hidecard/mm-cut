/// v0.1.19: transitions (xfade/acrossfade), stickers, text
/// templates, freeze frame — timeline math, export graph, project
/// round-trip, and a real FFmpeg smoke proving the joined duration.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';

Clip clip(String id, double dur) =>
    Clip(id: id, name: id, sourcePath: '/tmp/$id.mp4', sourceDuration: dur);

void main() {
  const core = LocalCoreService();
  const settings = ExportSettings(width: 320, height: 240, fps: 30);

  test('transition overlap shrinks total and shifts starts', () {
    final clips = [
      clip('a', 4),
      clip('b', 4)
        ..transitionIn = TransitionType.fade
        ..transitionDuration = 1,
      clip('c', 4)
        ..transitionIn = TransitionType.slide
        ..transitionDuration = 0.5,
    ];
    expect(core.transitionDurations(clips), [0, 1, 0.5]);
    expect(core.clipStartTimes(clips), [0, 3, 6.5]);
    expect(core.totalDuration(clips), 10.5);
    // During overlap the incoming clip is current.
    expect(core.clipIndexAt(clips, 3.5), 1);
    expect(core.clipIndexAt(clips, 2.9), 0);
    expect(core.clipIndexAt(clips, 10.5), -1);
  });

  test('transition duration clamped to 90% of shortest side', () {
    final clips = [
      clip('a', 1),
      clip('b', 10)
        ..transitionIn = TransitionType.dissolve
        ..transitionDuration = 2,
    ];
    expect(core.transitionDurations(clips)[1], closeTo(0.9, 1e-9));
    expect(core.totalDuration(clips), closeTo(10.1, 1e-9));
    // First clip transition ignored; tiny duration = plain cut.
    final first = [
      clip('a', 4)..transitionIn = TransitionType.fade,
      clip('b', 4)
        ..transitionIn = TransitionType.fade
        ..transitionDuration = 0.01,
    ];
    expect(core.transitionDurations(first), [0, 0]);
    expect(core.totalDuration(first), 8);
  });

  test('split refuses inside overlap, right half has no transition', () {
    final clips = [
      clip('a', 4),
      clip('b', 4)
        ..transitionIn = TransitionType.fade
        ..transitionDuration = 1,
    ];
    expect(core.splitAt(clips, 3.5).length, 2); // inside overlap
    final split = core.splitAt(clips, 5); // 2s into clip b
    expect(split.length, 3);
    expect(split[1].transitionIn, TransitionType.fade);
    expect(split[2].transitionIn, TransitionType.none);
    expect(core.totalDuration(split), 7);
  });

  test('export graph: xfade/acrossfade offsets, cut concat, music trim', () {
    final clips = [
      clip('a', 4),
      clip('b', 4)
        ..transitionIn = TransitionType.fade
        ..transitionDuration = 1,
      clip('c', 4), // plain cut after b
      clip('d', 4)
        ..transitionIn = TransitionType.slide
        ..transitionDuration = 0.5,
    ];
    final withMusic = const ExportSettings(
      width: 320,
      height: 240,
      fps: 30,
      backgroundTrack: BackgroundTrack(
        name: 'm',
        sourcePath: '/tmp/m.mp3',
        volume: 0.5,
      ),
    );
    final plan = core.exportPlan(clips, withMusic, 'out.mp4').join(' ');
    expect(
      plan,
      contains(
        '[v0][v1]xfade=transition=fade:duration=1.000:offset=3.000[xv1]',
      ),
    );
    expect(plan, contains('[a0][a1]acrossfade=d=1.000[xa1]'));
    expect(plan, contains('[xv1][v2]concat=n=2:v=1:a=0[xv2]'));
    expect(plan, contains('[xa1][a2]concat=n=2:v=0:a=1[xa2]'));
    // acc after a+b+c = 4+3+4 = 11; slide offset = 11-0.5.
    expect(
      plan,
      contains('xfade=transition=slideleft:duration=0.500:offset=10.500[xv3]'),
    );
    // Music trimmed to adjusted total 14.5, not 16.
    expect(plan, contains('atrim=0:14.500'));
    expect(plan, isNot(contains('concat=n=4')));
  });

  test('sticker + freeze frame in export plan', () {
    final frozen = clip('a', 10)
      ..freezeFrame = true
      ..freezeDuration = 2.5
      ..sticker = 'NEW!'
      ..stickerPosition = StickerPosition.bottomRight;
    expect(frozen.duration, 2.5);
    final plan = core
        .exportPlan([frozen, clip('b', 3)], settings, 'o.mp4')
        .join(' ');
    expect(plan, contains('trim=start_frame=0:end_frame=1'));
    expect(plan, contains('loop=loop=-1:size=1:start=0'));
    expect(plan, contains('trim=duration=2.500'));
    // Frozen clip audio is generated silence, not source audio.
    expect(plan, contains('anullsrc'));
    expect(plan, isNot(contains('[0:a]')));
    expect(plan, contains("drawtext=text='NEW!'"));
    expect(plan, contains('x=w-text_w-w/24:y=h-text_h-h/8'));
    // Freeze split halves duration.
    final split = core.splitAt([frozen], 1);
    expect(split.map((c) => c.duration), [1, 1.5]);
  });

  test('templates and presets exist; project round-trips new fields', () {
    expect(textTemplates.length, greaterThanOrEqualTo(4));
    expect(stickerPresets, isNotEmpty);
    final project = MmCutProject(
      clips: [
        clip('a', 4)..sticker = '⭐',
        clip('b', 4)
          ..transitionIn = TransitionType.dissolve
          ..transitionDuration = 0.8
          ..freezeFrame = true
          ..freezeDuration = 3,
      ],
      cues: [],
    );
    final loaded = MmCutProject.decode(project.encode());
    expect(loaded.clips[0].sticker, '⭐');
    expect(loaded.clips[1].transitionIn, TransitionType.dissolve);
    expect(loaded.clips[1].transitionDuration, 0.8);
    expect(loaded.clips[1].freezeFrame, isTrue);
    expect(loaded.clips[1].duration, 3);
  });

  final locator = FfmpegLocator();
  final ffmpeg = locator.locate('ffmpeg');
  final ffprobe = locator.locate('ffprobe');
  test(
    'FFmpeg smoke: fade + slide + sticker + freeze joined duration',
    () async {
      final temp = await Directory.systemTemp.createTemp('mmcut-xfade');
      addTearDown(() => temp.delete(recursive: true));
      Future<String> gen(String name, String color, int freq) async {
        final path = '${temp.path}/$name.mp4';
        final r = await Process.run(ffmpeg!, [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'color=c=$color:size=320x240:rate=30:duration=3',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=$freq:duration=3',
          '-c:v',
          'libx264',
          '-pix_fmt',
          'yuv420p',
          '-c:a',
          'aac',
          '-shortest',
          path,
        ]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
        return path;
      }

      final a = await gen('a', 'red', 440);
      final b = await gen('b', 'green', 550);
      final c = await gen('c', 'blue', 660);
      final clips = [
        Clip(id: 'a', name: 'a', sourcePath: a, sourceDuration: 3)
          ..sticker = 'HI',
        Clip(id: 'b', name: 'b', sourcePath: b, sourceDuration: 3)
          ..transitionIn = TransitionType.fade
          ..transitionDuration = 1,
        Clip(id: 'c', name: 'c', sourcePath: c, sourceDuration: 3)
          ..transitionIn = TransitionType.slide
          ..transitionDuration = 0.5
          ..freezeFrame = true
          ..freezeDuration = 2,
      ];
      // 3 + (3-1) + (2-0.5) = 6.5s expected.
      expect(core.totalDuration(clips), 6.5);
      final out = '${temp.path}/out.mp4';
      final args = core.exportPlan(clips, settings, out);
      final r = await Process.run(
        args.first == 'ffmpeg' ? ffmpeg! : args.first,
        args.sublist(1),
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final probe = await Process.run(ffprobe!, [
        '-v',
        'error',
        '-show_entries',
        'format=duration',
        '-of',
        'csv=p=0',
        out,
      ]);
      final duration = double.parse((probe.stdout as String).trim());
      expect(duration, closeTo(6.5, 0.35), reason: 'duration=$duration');
    },
    skip: (ffmpeg == null || ffprobe == null)
        ? 'ffmpeg/ffprobe not installed'
        : false,
  );
}
