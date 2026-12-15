/// v0.1.15 clip effects: speed, volume/mute, filter presets, fades,
/// text overlay, fit/crop — model, export plan, and a real FFmpeg
/// graph smoke (skipped honestly when ffmpeg/ffprobe are absent).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/ffmpeg_tools.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/models.dart';

Clip clip({
  double speed = 1,
  double volume = 1,
  FilterPreset filter = FilterPreset.none,
  double fadeIn = 0,
  double fadeOut = 0,
  String textOverlay = '',
}) => Clip(
  id: 'a',
  name: 'A',
  sourcePath: '/tmp/a.mp4',
  sourceDuration: 10,
  speed: speed,
  volume: volume,
  filter: filter,
  fadeIn: fadeIn,
  fadeOut: fadeOut,
  textOverlay: textOverlay,
);

void main() {
  const core = LocalCoreService();

  test('speed scales timeline duration and split mapping', () {
    final fast = clip(speed: 2);
    expect(fast.duration, 5);
    expect(clip(speed: 0.5).duration, 20);
    expect(clip(speed: 99).effectiveSpeed, 4);
    expect(clip(speed: double.nan).effectiveSpeed, 1);
    // Split at timeline 2.5s of a 2x clip cuts source at 5s.
    final parts = core.splitAt([fast], 2.5);
    expect(parts.length, 2);
    expect(parts[0].trimEnd, 5);
    expect(parts[1].trimStart, 5);
    expect(parts[1].effectiveSpeed, 2);
    expect(core.totalDuration(parts), 5);
  });

  test('export plan carries speed/volume/filter/fades/text/crop', () {
    final plan = core.exportPlan(
      [
        clip(
          speed: 0.25,
          volume: 0,
          filter: FilterPreset.warm,
          fadeIn: 1,
          fadeOut: 2,
          textOverlay: "Hello: 100% [Mm Cut]",
        ),
      ],
      const ExportSettings(width: 320, height: 240, fitMode: FitMode.crop),
      'out.mp4',
    );
    final joined = plan.join(' ');
    expect(joined, contains('force_original_aspect_ratio=increase'));
    expect(joined, contains('crop=320:240'));
    expect(joined, contains('setpts=(PTS-STARTPTS)/0.250'));
    expect(joined, contains('atempo=0.500,atempo=0.500'));
    expect(joined, contains('volume=0.000'));
    expect(joined, contains('colorbalance=rs=0.12'));
    expect(joined, contains('fade=t=in:st=0:d=1.000'));
    // duration 40s at 0.25x, fade-out starts at 38s.
    expect(joined, contains('fade=t=out:st=38.000:d=2.000'));
    expect(joined, contains('afade=t=out:st=38.000:d=2.000'));
    expect(joined, contains(r"drawtext=text='Hello\: 100\% \[Mm Cut\]'"));
  });

  test('defaults keep the plain plan (pad, no effects)', () {
    final joined = core
        .exportPlan([clip()], const ExportSettings(), 'out.mp4')
        .join(' ');
    expect(joined, contains('pad=1080:1920'));
    expect(joined, isNot(contains('atempo')));
    expect(joined, isNot(contains('drawtext')));
    expect(joined, isNot(contains('fade=')));
  });

  final locator = FfmpegLocator();
  final ffmpeg = locator.locate('ffmpeg');
  final ffprobe = locator.locate('ffprobe');

  test(
    'real FFmpeg: all effects graph renders, duration follows speed',
    () async {
      final temp = await Directory.systemTemp.createTemp('mmcut-fx');
      addTearDown(() => temp.delete(recursive: true));
      final input = '${temp.path}/input.mp4';
      final gen = await Process.run(ffmpeg!, [
        '-y', '-f', 'lavfi', '-i',
        'testsrc2=size=320x240:rate=30:duration=4',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=4',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac',
        '-shortest', input,
      ]);
      expect(gen.exitCode, 0, reason: '${gen.stderr}');

      Clip real(String id, double s, double e) => Clip(
        id: id,
        name: id,
        sourcePath: input,
        sourceDuration: 4,
        trimStart: s,
        trimEnd: e,
        speed: 2, // 2s window -> 1s on timeline
        volume: 0.5,
        filter: FilterPreset.vivid,
        fadeIn: 0.2,
        fadeOut: 0.2,
        textOverlay: 'Mm Cut fx',
      );
      final output = '${temp.path}/export.mp4';
      final plan = core.exportPlan(
        [real('a', 0, 2), real('b', 2, 4)],
        const ExportSettings(width: 240, height: 320, fitMode: FitMode.crop),
        output,
      );
      final run = await Process.run(plan.first, plan.skip(1).toList());
      expect(run.exitCode, 0, reason: '${run.stderr}');
      final probe = await Process.run(ffprobe!, ffprobeArgs(output));
      final info = parseFfprobeJson(probe.stdout as String)!;
      expect(info.width, 240);
      expect(info.height, 320);
      expect(info.hasAudio, isTrue);
      // Two 1s timeline clips = ~2s total.
      expect(info.durationSeconds, closeTo(2.0, 0.4));
    },
    skip: ffmpeg == null || ffprobe == null
        ? 'ffmpeg/ffprobe not installed'
        : false,
  );
}
