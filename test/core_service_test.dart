import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';

void main() {
  const core = LocalCoreService();

  List<Clip> demo() => [
    Clip(id: 'a', name: 'A', sourcePath: 'demo://a', sourceDuration: 10),
    Clip(
      id: 'b',
      name: 'B',
      sourcePath: 'demo://b',
      sourceDuration: 20,
      trimStart: 5,
      trimEnd: 15,
    ),
  ];

  test('total duration sums trimmed clips', () {
    expect(core.totalDuration(demo()), 20);
  });

  test('clipIndexAt finds clip under playhead', () {
    final clips = demo();
    expect(core.clipIndexAt(clips, 0), 0);
    expect(core.clipIndexAt(clips, 9.9), 0);
    expect(core.clipIndexAt(clips, 10), 1);
    expect(core.clipIndexAt(clips, 25), -1);
  });

  test('splitAt splits inside a clip and keeps total duration', () {
    final result = core.splitAt(demo(), 4);
    expect(result.length, 3);
    expect(result[0].duration, 4);
    expect(result[1].duration, 6);
    expect(core.totalDuration(result), 20);
  });

  test('splitAt respects trim offset', () {
    // Second clip starts at t=10, trimmed from source 5s; split at t=14
    // must cut the source at 9s.
    final result = core.splitAt(demo(), 14);
    expect(result.length, 3);
    expect(result[1].trimEnd, 9);
    expect(result[2].trimStart, 9);
  });

  test('splitAt on a boundary is a no-op', () {
    expect(core.splitAt(demo(), 10).length, 2);
    expect(core.splitAt(demo(), 0).length, 2);
  });

  test('clampTrim keeps a valid window', () {
    final clip = demo().first;
    final r = core.clampTrim(clip, 8, 8);
    expect(r.end - r.start, greaterThanOrEqualTo(0.1));
    final r2 = core.clampTrim(clip, -5, 99);
    expect(r2.start, 0);
    expect(r2.end, 10);
  });

  test('captionsToSrt formats cues sorted by start', () {
    final srt = core.captionsToSrt([
      CaptionCue(id: '2', start: 3, end: 4.5, text: 'Second'),
      CaptionCue(id: '1', start: 0, end: 2, text: 'First'),
    ]);
    expect(srt, contains('1\n00:00:00,000 --> 00:00:02,000\nFirst'));
    expect(srt, contains('2\n00:00:03,000 --> 00:00:04,500\nSecond'));
  });

  test('exportPlan builds ffmpeg args with concat and no watermark', () {
    final plan = core.exportPlan(demo(), const ExportSettings(), 'out.mp4');
    expect(plan.first, 'ffmpeg');
    expect(plan.join(' '), contains('concat=n=2:v=1:a=1'));
    expect(plan.join(' '), contains('scale=1080:1920'));
    expect(plan.last, 'out.mp4');
    expect(const ExportSettings().watermark, isFalse);
  });

  test('clipIndexAt rejects negative, NaN and exact end', () {
    final clips = demo();
    expect(core.clipIndexAt(clips, -1), -1);
    expect(core.clipIndexAt(clips, double.nan), -1);
    expect(core.clipIndexAt(clips, 20), -1);
    expect(core.clipIndexAt(const [], 0), -1);
  });

  test('repeated split keeps clip ids unique', () {
    var clips = core.splitAt(demo(), 4); // a, a-b, b
    clips = core.splitAt(clips, 2); // split left half again
    final ids = clips.map((c) => c.id).toList();
    expect(ids.toSet().length, ids.length, reason: 'duplicate ids: $ids');
    expect(core.totalDuration(clips), 20);
  });

  test('clip constructor normalizes invalid trim and duration', () {
    final reversed = Clip(
      id: 'x',
      name: 'X',
      sourcePath: 'demo://x',
      sourceDuration: 10,
      trimStart: 8,
      trimEnd: 2,
    );
    expect(reversed.trimStart, 2);
    expect(reversed.trimEnd, 8);
    final bad = Clip(
      id: 'y',
      name: 'Y',
      sourcePath: 'demo://y',
      sourceDuration: -5,
    );
    expect(bad.sourceDuration, 0);
    expect(bad.duration, 0);
  });

  test('captionsToSrt normalizes invalid cues', () {
    final srt = core.captionsToSrt([
      CaptionCue(id: 'e', start: 0, end: 1, text: '   '),
      // Fields mutated past the constructor, as the editor can do.
      CaptionCue(id: 'n', start: 0, end: 1, text: 'Neg\n\n\nlines')
        ..start = -2
        ..end = -1,
      CaptionCue(id: 'z', start: 5, end: 5, text: 'Zero'),
    ]);
    expect(srt, contains('1\n00:00:00,000 --> 00:00:00,500\nNeg\nlines'));
    expect(srt, contains('2\n00:00:05,000 --> 00:00:05,500\nZero'));
  });

  test('exportPlan multi-clip: filter_complex only, normalized inputs', () {
    final plan = core.exportPlan(demo(), const ExportSettings(), 'out.mp4');
    expect(plan, isNot(contains('-vf')));
    final graph = plan[plan.indexOf('-filter_complex') + 1];
    expect(graph, contains('[0:v]scale=1080:1920'));
    expect(graph, contains('[v0][a0][v1][a1]concat=n=2:v=1:a=1'));
  });

  test('exportPlan forces even dimensions and rejects empty input', () {
    final plan = core.exportPlan(
      [demo().first],
      const ExportSettings(width: 405, height: 721, fps: 0),
      'out.mp4',
    );
    expect(plan.join(' '), contains('scale=404:720'));
    expect(plan.join(' '), contains('fps=1'));
    expect(
      () => core.exportPlan(const [], const ExportSettings(), 'out.mp4'),
      throwsArgumentError,
    );
    expect(
      () => core.exportPlan(demo(), const ExportSettings(), ' '),
      throwsArgumentError,
    );
  });

  test('settingsFor returns even dimensions', () {
    final s = settingsFor(AspectPreset.vertical, 720);
    expect(s.width, 404);
    expect(s.height, 720);
    expect(settingsFor(AspectPreset.wide, 1080).width, 1920);
  });

  test('model manager rejects unknown ids, honest for known ids', () async {
    final manager = LocalModelManager(
      downloader: const UnavailableModelDownloader(),
      storage: InMemoryModelStorage(),
    );
    expect(() => manager.stateOf('nope'), throwsArgumentError);
    expect(manager.stateOf('whisper-base'), ModelState.notInstalled);
    // Whisper base is pinned now; with no downloader wired the install
    // fails honestly instead of pretending. Unpinned entries refuse.
    await expectLater(manager.install('whisper-base'), throwsStateError);
    await expectLater(manager.install('whisper-small'), throwsStateError);
    await expectLater(manager.install('nope'), throwsArgumentError);
  });

  test('AI jobs are honest: no model installed in v0.1', () {
    expect(aiJobs.length, 3);
    expect(aiJobs.every((j) => !j.modelInstalled), isTrue);
  });
}
