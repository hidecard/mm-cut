/// v0.1.20: caption style presets (burn-in force_style + preview),
/// silence auto-cut (silencedetect parse -> keep ranges -> apply),
/// noise reduction (afftdn), zoom in/out animation preset
/// (zoompan) — unit tests plus a real FFmpeg smoke.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/ffmpeg_tools.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/core/silence_cut.dart';
import 'package:mm_cut/ui/preview_frame.dart';

Clip clip(String id, double dur) =>
    Clip(id: id, name: id, sourcePath: '/tmp/$id.mp4', sourceDuration: dur);

class FakeHandle implements ProcessHandle {
  FakeHandle(this.stderr, this.exit);
  final List<String> stderr;
  final int exit;
  @override
  Stream<String> get stdoutLines => const Stream.empty();
  @override
  Stream<String> get stderrLines => Stream.fromIterable(stderr);
  @override
  Future<int> get exitCode async => exit;
  @override
  bool kill() => false;
}

void main() {
  const core = LocalCoreService();
  const settings = ExportSettings(width: 320, height: 240, fps: 30);

  group('caption styles', () {
    test('each preset has distinct size/colour/position force_style', () {
      final styles = CaptionStylePreset.values.map((s) => s.forceStyle).toSet();
      expect(styles.length, CaptionStylePreset.values.length);
      expect(
        CaptionStylePreset.classic.forceStyle,
        contains('FontSize=18,PrimaryColour=&HFFFFFF'),
      );
      expect(
        CaptionStylePreset.largeYellow.forceStyle,
        contains('FontSize=24,PrimaryColour=&H0000FFFF'),
      );
      expect(CaptionStylePreset.topWhite.forceStyle, contains('Alignment=8'));
      expect(CaptionStylePreset.centerCyan.forceStyle, contains('Alignment=5'));
      expect(
        CaptionStylePreset.fromName('largeYellow'),
        CaptionStylePreset.largeYellow,
      );
      expect(CaptionStylePreset.fromName('nope'), CaptionStylePreset.classic);
      expect(CaptionStylePreset.fromName(null), CaptionStylePreset.classic);
    });

    test('burn-in plan uses the selected style force_style', () {
      final plan = core.exportPlan(
        [clip('a', 4), clip('b', 4)],
        const ExportSettings(
          width: 320,
          height: 240,
          burnCaptions: true,
          captionStyle: CaptionStylePreset.largeYellow,
        ),
        'out.mp4',
        burnInSrtPath: '/tmp/caps.srt',
      );
      final joined = plan.join(' ');
      expect(joined, contains("force_style='FontSize=24"));
      expect(joined, contains('PrimaryColour=&H0000FFFF'));
      expect(joined, contains('Alignment=2,MarginV=32'));
    });

    testWidgets('preview caption follows style colour/size/position', (
      tester,
    ) async {
      Widget host(CaptionStylePreset style) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 640,
            child: PreviewFrame(
              clip: clip('a', 10),
              localTime: 1,
              cue: CaptionCue(id: 'c', start: 0, end: 3, text: 'Hello'),
              captionStyle: style,
            ),
          ),
        ),
      );
      await tester.pumpWidget(host(CaptionStylePreset.largeYellow));
      var text = tester.widget<Text>(find.byKey(const Key('preview-caption')));
      expect(text.style!.color, const Color(0xFFFFFF00));
      expect(text.style!.fontSize, 22);
      expect(text.style!.fontWeight, FontWeight.w800);
      final bottomY = tester
          .getTopLeft(find.byKey(const Key('preview-caption')))
          .dy;
      expect(bottomY, greaterThan(500));

      await tester.pumpWidget(host(CaptionStylePreset.topWhite));
      text = tester.widget<Text>(find.byKey(const Key('preview-caption')));
      expect(text.style!.fontSize, 14);
      final topY = tester
          .getTopLeft(find.byKey(const Key('preview-caption')))
          .dy;
      expect(topY, lessThan(100));

      await tester.pumpWidget(host(CaptionStylePreset.centerCyan));
      final centerY = tester
          .getCenter(find.byKey(const Key('preview-caption')))
          .dy;
      expect(centerY, closeTo(320, 60));
    });
  });

  group('silence auto-cut', () {
    test('parseSilencedetect parses real-shaped stderr', () {
      const stderr = '''
[silencedetect @ 0x55] silence_start: 0.499955
[silencedetect @ 0x55] silence_end: 2.500045 | silence_duration: 2.000091
frame=  100 fps= 30 time=00:00:03.00
[silencedetect @ 0x55] silence_start: 4.0
[silencedetect @ 0x55] silence_end: 4.6 | silence_duration: 0.6
''';
      final ranges = parseSilencedetect(stderr);
      expect(ranges.length, 2);
      expect(ranges[0].start, closeTo(0.5, 0.001));
      expect(ranges[0].end, closeTo(2.5, 0.001));
      expect(ranges[1].duration, closeTo(0.6, 0.001));
    });

    test('trailing silence_start needs totalDuration, never guessed', () {
      const stderr = 'silence_start: 3.0\n';
      expect(parseSilencedetect(stderr), isEmpty);
      final closed = parseSilencedetect(stderr, totalDuration: 5);
      expect(closed.single.start, 3);
      expect(closed.single.end, 5);
    });

    test('overlapping ranges merge, junk dropped', () {
      const stderr = '''
silence_start: 1.0
silence_end: 2.0 | silence_duration: 1.0
silence_start: 1.5
silence_end: 3.0 | silence_duration: 1.5
silence_end: 9.0 | silence_duration: 1.0
''';
      final ranges = parseSilencedetect(stderr);
      expect(ranges.length, 1);
      expect(ranges.single.start, 1);
      expect(ranges.single.end, 3);
    });

    test('keep ranges invert silence with pad and minKeep', () {
      final keeps = silenceKeepRanges(
        [const SilenceRange(1, 3), const SilenceRange(4.5, 5)],
        windowStart: 0,
        windowEnd: 6,
      );
      // pad 0.15 kept each side: 0..1.15, 2.85..4.65, 4.85..6
      // (last keep 1.15 >= minKeep; middle 1.8).
      expect(keeps.length, 3);
      expect(keeps[0].end, closeTo(1.15, 1e-9));
      expect(keeps[1].start, closeTo(2.85, 1e-9));
      expect(keeps[1].end, closeTo(4.65, 1e-9));
      expect(keeps[2].start, closeTo(4.85, 1e-9));
      // All silent -> no keeps.
      expect(
        silenceKeepRanges(
          [const SilenceRange(0, 6)],
          windowStart: 0,
          windowEnd: 6,
        ),
        isEmpty,
      );
    });

    test('apply splits into kept pieces, ids unique, transition kept', () {
      final c = clip('a', 10)
        ..trimStart = 1
        ..trimEnd = 9
        ..transitionIn = TransitionType.fade;
      final result = applySilenceCut(
        c,
        [const SilenceRange(3, 5), const SilenceRange(7, 8)],
        existingIds: {'a', 'a-s1'},
      );
      expect(result.changed, isTrue);
      expect(result.clips.length, 3);
      expect(result.clips[0].id, 'a');
      expect(result.clips[0].transitionIn, TransitionType.fade);
      expect(result.clips[0].trimStart, 1);
      expect(result.clips[0].trimEnd, closeTo(3.15, 1e-9));
      expect(result.clips[1].trimStart, closeTo(4.85, 1e-9));
      expect(result.clips[1].transitionIn, TransitionType.none);
      expect(result.clips[1].id, isNot('a-s1')); // collision avoided
      final ids = result.clips.map((x) => x.id).toSet();
      expect(ids.length, 3);
      // Removed: (5-3-0.3) + (8-7-0.3) = 2.4 source seconds.
      expect(result.removedSeconds, closeTo(2.4, 1e-9));
      expect(result.removedParts, 2);
      expect(
        result.clips.fold(0.0, (sum, x) => sum + x.duration),
        closeTo(8 - 2.4, 1e-9),
      );
    });

    test('apply is honest no-op for all-silent/image/no-silence', () {
      final c = clip('a', 4);
      expect(
        applySilenceCut(
          c,
          [const SilenceRange(0, 4)],
          existingIds: {'a'},
        ).changed,
        isFalse,
      );
      expect(applySilenceCut(c, const [], existingIds: {'a'}).changed, isFalse);
      final photo = Clip(
        id: 'p',
        name: 'p',
        sourcePath: '/tmp/p.png',
        sourceDuration: 0,
        kind: ClipKind.image,
      );
      final photoResult = applySilenceCut(
        photo,
        [const SilenceRange(0, 2)],
        existingIds: {'p'},
      );
      expect(photoResult.changed, isFalse);
      expect(photoResult.clips.single, same(photo));
    });

    test('detect args seek the trim window with threshold', () {
      final args = silenceDetectArgs(
        inputPath: '/tmp/a.mp4',
        trimStart: 1.5,
        trimEnd: 8,
        minDuration: 0.8,
      );
      expect(args, containsAllInOrder(['-ss', '1.500', '-to', '8.000']));
      expect(args.join(' '), contains('silencedetect=noise=-35.0dB:d=0.800'));
    });

    test('process detector offsets ranges to source time', () async {
      final detector = ProcessSilenceDetector(
        ffmpegPath: 'ffmpeg',
        starter: (exe, args) async => FakeHandle([
          '[silencedetect @ 0x1] silence_start: 0.5',
          '[silencedetect @ 0x1] silence_end: 2.5 | silence_duration: 2.0',
        ], 0),
      );
      final c = clip('a', 10)
        ..trimStart = 2
        ..trimEnd = 8;
      final ranges = await detector.detect(c);
      expect(ranges.single.start, 2.5);
      expect(ranges.single.end, 4.5);
    });

    test('process detector fails honestly on ffmpeg error / demo', () async {
      final detector = ProcessSilenceDetector(
        ffmpegPath: 'ffmpeg',
        starter: (exe, args) async => FakeHandle(['bad input'], 1),
      );
      await expectLater(detector.detect(clip('a', 4)), throwsStateError);
      final demo = Clip(
        id: 'd',
        name: 'd',
        sourcePath: 'demo://x',
        sourceDuration: 4,
      );
      await expectLater(detector.detect(demo), throwsStateError);
      const unavailable = UnavailableSilenceDetector('no ffmpeg');
      expect(unavailable.isAvailable, isFalse);
      await expectLater(unavailable.detect(clip('a', 4)), throwsStateError);
    });
  });

  group('noise reduction + zoom animation', () {
    test('afftdn in audio chain only when toggled', () {
      final on = core.exportPlan(
        [clip('a', 4)..noiseReduction = true],
        settings,
        'out.mp4',
      );
      expect(on.join(' '), contains('afftdn=nr=12:nf=-25'));
      final off = core.exportPlan([clip('a', 4)], settings, 'out.mp4');
      expect(off.join(' '), isNot(contains('afftdn')));
    });

    test('zoompan ramp for zoom in/out, absent for none', () {
      final zoomIn = core.exportPlan(
        [clip('a', 4)..animation = AnimationPreset.zoomIn],
        settings,
        'out.mp4',
      );
      final joinedIn = zoomIn.join(' ');
      // 4s * 30fps = 120 frames.
      expect(joinedIn, contains(r"zoompan=z='min(1+0.5*on/120\,1.5)'"));
      expect(joinedIn, contains('s=320x240:fps=30'));
      final zoomOut = core.exportPlan(
        [clip('a', 4)..animation = AnimationPreset.zoomOut],
        settings,
        'out.mp4',
      );
      expect(zoomOut.join(' '), contains(r"max(1.5-0.5*on/120\,1)"));
      final none = core.exportPlan([clip('a', 4)], settings, 'out.mp4');
      expect(none.join(' '), isNot(contains('zoompan')));
      expect(AnimationPreset.fromName('zoomIn'), AnimationPreset.zoomIn);
      expect(AnimationPreset.fromName('x'), AnimationPreset.none);
    });

    test('previewZoomScale mirrors the ramp', () {
      final zoomIn = clip('a', 4)..animation = AnimationPreset.zoomIn;
      expect(previewZoomScale(zoomIn, 0), 1);
      expect(previewZoomScale(zoomIn, 2), 1.25);
      expect(previewZoomScale(zoomIn, 4), 1.5);
      expect(previewZoomScale(zoomIn, 99), 1.5);
      final zoomOut = clip('a', 4)..animation = AnimationPreset.zoomOut;
      expect(previewZoomScale(zoomOut, 0), 1.5);
      expect(previewZoomScale(zoomOut, 4), 1);
      expect(previewZoomScale(clip('a', 4), 2), 1);
    });

    test('project round-trip keeps style/denoise/animation', () {
      final project = MmCutProject(
        clips: [
          clip('a', 4)
            ..noiseReduction = true
            ..animation = AnimationPreset.zoomOut,
        ],
        cues: const [],
        burnCaptions: true,
        captionStyle: CaptionStylePreset.centerCyan,
      );
      final decoded = MmCutProject.decode(project.encode());
      expect(decoded.captionStyle, CaptionStylePreset.centerCyan);
      expect(decoded.clips.single.noiseReduction, isTrue);
      expect(decoded.clips.single.animation, AnimationPreset.zoomOut);
      // Old project JSON without the new fields still loads.
      final old = MmCutProject.decode(
        '{"app":"mm-cut","version":1,"clips":[{"id":"a","name":"A",'
        '"sourcePath":"/tmp/a.mp4","sourceDuration":4}],"cues":[]}',
      );
      expect(old.captionStyle, CaptionStylePreset.classic);
      expect(old.clips.single.noiseReduction, isFalse);
      expect(old.clips.single.animation, AnimationPreset.none);
    });
  });

  group('real FFmpeg smoke', () {
    final locator = FfmpegLocator();
    final ffmpeg = locator.locate('ffmpeg');
    final ffprobe = locator.locate('ffprobe');

    test(
      'silencedetect + cut + zoom + afftdn + styled burn-in export',
      () async {
        final temp = await Directory.systemTemp.createTemp('mmcut-v20');
        addTearDown(() => temp.delete(recursive: true));
        final input = '${temp.path}/input.mp4';
        // 1s tone, 2s silence, 1s tone over 4s test pattern.
        final gen = await Process.run(ffmpeg!, [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'testsrc2=size=320x240:rate=30:duration=4',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:duration=1',
          '-f',
          'lavfi',
          '-i',
          'anullsrc=r=44100:cl=stereo',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=660:duration=1',
          '-filter_complex',
          '[2:a]atrim=0:2[sil];[1:a][sil][3:a]concat=n=3:v=0:a=1[a]',
          '-map',
          '0:v',
          '-map',
          '[a]',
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

        final source = Clip(
          id: 'a',
          name: 'A',
          sourcePath: input,
          sourceDuration: 4,
        );
        final detector = ProcessSilenceDetector(
          ffmpegPath: ffmpeg,
          starter: ioProcessStarter,
        );
        final ranges = await detector.detect(source);
        expect(ranges.length, 1, reason: '$ranges');
        expect(ranges.single.start, closeTo(1.0, 0.25));
        expect(ranges.single.end, closeTo(3.0, 0.25));

        final cut = applySilenceCut(source, ranges, existingIds: {'a'});
        expect(cut.changed, isTrue);
        expect(cut.clips.length, 2);
        // ~2.3s kept (1.15 + 1.15 with pad).
        final kept = cut.clips.fold(0.0, (sum, c) => sum + c.duration);
        expect(kept, closeTo(2.3, 0.3));

        for (final piece in cut.clips) {
          piece
            ..noiseReduction = true
            ..animation = AnimationPreset.zoomIn;
        }
        final srt = '${temp.path}/caps.srt';
        await File(srt).writeAsString(
          core.captionsToSrt([
            CaptionCue(id: 'c1', start: 0, end: 2, text: 'Styled caption'),
          ]),
        );
        final output = '${temp.path}/export.mp4';
        final plan = core.exportPlan(
          cut.clips,
          const ExportSettings(
            width: 320,
            height: 240,
            fps: 30,
            burnCaptions: true,
            captionStyle: CaptionStylePreset.largeYellow,
          ),
          output,
          burnInSrtPath: srt,
        );
        final joined = plan.join(' ');
        expect(joined, contains('zoompan'));
        expect(joined, contains('afftdn=nr=12:nf=-25'));
        expect(joined, contains('FontSize=24'));

        final executor = ProcessFfmpegExportExecutor();
        final events = await executor
            .run(plan, totalDurationSeconds: kept)
            .toList();
        expect(
          events.last.state,
          ExportState.completed,
          reason: events.map((e) => e.message).join('\n'),
        );
        final probeRun = await Process.run(ffprobe!, ffprobeArgs(output));
        final info = parseFfprobeJson(probeRun.stdout as String)!;
        expect(info.hasVideo, isTrue);
        expect(info.hasAudio, isTrue);
        expect(info.width, 320);
        expect(info.height, 240);
        expect(info.durationSeconds, closeTo(kept, 0.4));
      },
      skip: (ffmpeg == null || ffprobe == null)
          ? 'ffmpeg/ffprobe not installed on this machine'
          : false,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
