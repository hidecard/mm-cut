/// v0.1.17: photo clips, background music, rotate/flip, reverse —
/// model, export plan, project round-trip, real FFmpeg smoke.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/ffmpeg_tools.dart';
import 'package:mm_cut/core/media_import.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';

void main() {
  const core = LocalCoreService();

  test('photo clip: editable duration, split halves it', () {
    final photo = clipFromImage(
      MediaSource(path: '/tmp/pic.jpg'),
      id: 'p1',
      durationSeconds: 4,
    );
    expect(photo.isImage, isTrue);
    expect(photo.duration, 4);
    expect(photo.hasAudio, isFalse);
    expect(cleanImageDuration(999), 60);
    expect(cleanImageDuration(double.nan), 3);
    final parts = core.splitAt([photo], 1.5);
    expect(parts.map((c) => c.duration), [1.5, 2.5]);
    expect(parts.every((c) => c.isImage), isTrue);
    expect(
      () => clipFromImage(MediaSource(path: '/tmp/x.mp4'), id: 'x'),
      throwsStateError,
    );
  });

  test('export plan: image loop + silence, music amix looped', () {
    final photo = clipFromImage(
      MediaSource(path: '/tmp/pic.png'),
      id: 'p1',
      durationSeconds: 2,
    );
    final video = Clip(
      id: 'v',
      name: 'V',
      sourcePath: '/tmp/v.mp4',
      sourceDuration: 10,
      trimEnd: 3,
    );
    final plan = core.exportPlan(
      [photo, video],
      const ExportSettings(
        width: 320,
        height: 240,
        backgroundTrack: BackgroundTrack(
          name: 'song.mp3',
          sourcePath: '/tmp/song.mp3',
          volume: 0.4,
        ),
      ),
      'out.mp4',
    );
    final joined = plan.join(' ');
    expect(joined, contains('-loop 1 -framerate 30 -t 2.000 -i /tmp/pic.png'));
    expect(joined, contains('-stream_loop -1 -i /tmp/song.mp3'));
    expect(joined, contains('anullsrc')); // photo silence slot
    expect(joined, contains('concat=n=2'));
    expect(joined, contains('[2:a]'));
    expect(joined, contains('volume=0.400'));
    expect(joined, contains('atrim=0:5.000')); // 2s photo + 3s video
    expect(joined, contains('amix=inputs=2:duration=first'));
    expect(joined, contains('normalize=0'));
    expect(plan, contains('[aout]'));
  });

  test('export plan: rotate/flip/reverse filters', () {
    Clip mk({int rot = 0, bool fh = false, bool fv = false, bool rev = false}) =>
        Clip(
          id: 'a',
          name: 'A',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: 10,
          rotationDeg: rot,
          flipH: fh,
          flipV: fv,
          reversed: rev,
        );
    String graph(Clip c) => core
        .exportPlan([c, mk()], const ExportSettings(width: 320, height: 240), 'o.mp4')
        .join(' ');
    expect(graph(mk(rot: 90)), contains('[0:v]transpose=1,'));
    expect(graph(mk(rot: 270)), contains('[0:v]transpose=2,'));
    expect(graph(mk(rot: 180)), contains('[0:v]hflip,vflip,'));
    expect(graph(mk(fh: true, fv: true)), contains('[0:v]hflip,vflip,'));
    final rev = graph(mk(rev: true));
    expect(rev, contains('reverse,scale='));
    expect(rev, contains('[0:a]areverse,aresample'));
    expect(cleanRotation(450), 90);
    expect(cleanRotation(-90), 270);
  });

  test('project round-trip keeps photo/music/orient/reverse', () {
    final project = MmCutProject(
      clips: [
        clipFromImage(MediaSource(path: '/tmp/p.jpg'), id: 'p', durationSeconds: 5)
          ..rotationDeg = 90
          ..flipH = true,
        Clip(
          id: 'v',
          name: 'V',
          sourcePath: '/tmp/v.mp4',
          sourceDuration: 8,
          reversed: true,
        ),
      ],
      cues: const [],
      backgroundTrack: const BackgroundTrack(
        name: 'm.mp3',
        sourcePath: '/tmp/m.mp3',
        volume: 0.7,
        sourceDuration: 42,
      ),
    );
    final back = MmCutProject.decode(project.encode());
    expect(back.clips[0].isImage, isTrue);
    expect(back.clips[0].duration, 5);
    expect(back.clips[0].rotationDeg, 90);
    expect(back.clips[0].flipH, isTrue);
    expect(back.clips[1].reversed, isTrue);
    expect(back.backgroundTrack?.volume, 0.7);
    expect(back.backgroundTrack?.sourceDuration, 42);
  });

  final locator = FfmpegLocator();
  final ffmpeg = locator.locate('ffmpeg');
  final ffprobe = locator.locate('ffprobe');
  test(
    'real FFmpeg: photo + rotated/reversed video + music export',
    () async {
      final temp = await Directory.systemTemp.createTemp('mmcut-v117');
      addTearDown(() => temp.delete(recursive: true));
      Future<void> gen(List<String> args) async {
        final r = await Process.run(ffmpeg!, args);
        expect(r.exitCode, 0, reason: '${r.stderr}');
      }

      final photo = '${temp.path}/photo.png';
      await gen(['-y', '-f', 'lavfi', '-i', 'color=c=red:s=320x240', '-frames:v', '1', photo]);
      final video = '${temp.path}/video.mp4';
      await gen([
        '-y', '-f', 'lavfi', '-i', 'testsrc2=size=320x240:rate=30:duration=2',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=2',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', video,
      ]);
      final music = '${temp.path}/music.wav';
      await gen(['-y', '-f', 'lavfi', '-i', 'sine=frequency=880:duration=1', music]);

      final clips = [
        clipFromImage(MediaSource(path: photo), id: 'p', durationSeconds: 1),
        Clip(
          id: 'v', name: 'V', sourcePath: video, sourceDuration: 2,
          rotationDeg: 90, flipH: true, reversed: true,
        ),
      ];
      final output = '${temp.path}/export.mp4';
      final plan = core.exportPlan(
        clips,
        ExportSettings(
          width: 240, height: 320, fps: 30,
          backgroundTrack: BackgroundTrack(
            name: 'music.wav', sourcePath: music, volume: 0.5,
          ),
        ),
        output,
      );
      final events = await ProcessFfmpegExportExecutor()
          .run(plan, totalDurationSeconds: 3)
          .toList();
      expect(events.last.state, ExportState.completed,
          reason: events.map((e) => e.message).join('\n'));
      final probeRun = await Process.run(ffprobe!, ffprobeArgs(output));
      final info = parseFfprobeJson(probeRun.stdout as String)!;
      expect(info.hasVideo, isTrue);
      expect(info.hasAudio, isTrue);
      expect(info.width, 240);
      expect(info.height, 320);
      expect(info.durationSeconds, closeTo(3.0, 0.4));
    },
    skip: (ffmpeg == null || ffprobe == null)
        ? 'ffmpeg/ffprobe not installed on this machine'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
