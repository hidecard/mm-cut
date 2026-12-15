import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/music_cache_io.dart';
import 'package:mm_cut/core/music_library.dart';
import 'package:mm_cut/ui/editor_screen.dart';

void main() {
  test('catalog: 6+ loops, unique ids, sane durations', () {
    expect(bundledLoops.length, greaterThanOrEqualTo(6));
    final ids = bundledLoops.map((l) => l.id).toSet();
    expect(ids.length, bundledLoops.length);
    for (final loop in bundledLoops) {
      expect(loop.durationSeconds, inInclusiveRange(4, 32), reason: loop.id);
      expect(loop.bpm, inInclusiveRange(50, 140), reason: loop.id);
      expect(bundledLoopById(loop.id), same(loop));
    }
    expect(bundledLoopById('nope'), isNull);
  });

  test('render: deterministic, no clipping, audible RMS, seamless ends', () {
    for (final loop in bundledLoops) {
      final a = renderLoopSamples(loop);
      final b = renderLoopSamples(loop);
      expect(
        a.length,
        (loop.durationSeconds * musicSampleRate).round(),
        reason: loop.id,
      );
      var peak = 0.0;
      var sumSq = 0.0;
      for (var i = 0; i < a.length; i++) {
        expect(a[i], b[i], reason: '${loop.id} sample $i');
        peak = math.max(peak, a[i].abs());
        sumSq += a[i] * a[i];
      }
      expect(peak, closeTo(0.85, 0.01), reason: loop.id);
      final rms = math.sqrt(sumSq / a.length);
      expect(rms, greaterThan(0.03), reason: '${loop.id} rms $rms');
      // Loop seam: last->first step no bigger than typical steps.
      final seam = (a.first - a.last).abs();
      expect(seam, lessThan(0.2), reason: '${loop.id} seam $seam');
    }
  });

  test('WAV encode: RIFF header, 16-bit mono, exact size', () {
    final loop = bundledLoops.first;
    final wav = renderLoopWav(loop);
    final samples = (loop.durationSeconds * musicSampleRate).round();
    expect(wav.length, 44 + samples * 2);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
  });

  test('cache writer writes a real WAV and reuses it', () async {
    final loop = bundledLoopById('calm-pad')!;
    final path = await writeBundledLoop(loop);
    expect(path, isNotNull);
    final file = File(path!);
    expect(await file.exists(), isTrue);
    expect(await file.length(), renderLoopWav(loop).length);
    final again = await writeBundledLoop(loop);
    expect(again, path);
  });

  test('bundled loop as audio track: looped input in export plan', () {
    const core = LocalCoreService();
    final loop = bundledLoopById('upbeat-pluck')!;
    final plan = core.exportPlan(
      [Clip(id: 'a', name: 'a', sourcePath: '/tmp/a.mp4', sourceDuration: 20)],
      ExportSettings(
        audioTracks: [
          AudioTrack(
            id: 't1',
            name: '${loop.name} (bundled loop)',
            sourcePath: '/tmp/${loop.fileName}',
            volume: 0.5,
            loop: true,
            sourceDuration: loop.durationSeconds,
          ),
        ],
      ),
      '/tmp/out.mp4',
    );
    final joined = plan.join(' ');
    expect(joined, contains('-stream_loop -1 -i /tmp/${loop.fileName}'));
    expect(joined, contains('amix=inputs=2'));
  });

  testWidgets('Add bundled loop adds a music track', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          musicLoopWriter: (loop) async => '/tmp/${loop.fileName}',
        ),
      ),
    );
    await tester.pump();
    final section = find.text('Bundled music (license-free loops)');
    await tester.scrollUntilVisible(
      section,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(section, findsOneWidget);
    expect(find.textContaining('no copyrighted audio'), findsOneWidget);
    final addButtons = find.widgetWithText(TextButton, 'Add');
    expect(addButtons, findsNWidgets(bundledLoops.length));
    await tester.ensureVisible(addButtons.first);
    await tester.pump();
    await tester.tap(addButtons.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Calm Pad (bundled loop)'), findsWidgets);
  });

  test('FFmpeg smoke: generated loop mixes into an export', () async {
    final which = await Process.run('which', ['ffmpeg']);
    if (which.exitCode != 0) {
      markTestSkipped('ffmpeg not installed');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('mm-cut-music-');
    addTearDown(() => dir.delete(recursive: true));
    final loop = bundledLoopById('bright-arp')!;
    final wavPath = '${dir.path}/${loop.fileName}';
    await File(wavPath).writeAsBytes(renderLoopWav(loop));
    // Loop is ~7.5s; export 10s so -stream_loop must wrap it.
    final videoPath = '${dir.path}/in.mp4';
    var r = await Process.run('ffmpeg', [
      '-y',
      '-v',
      'error',
      '-f',
      'lavfi',
      '-i',
      'testsrc=size=320x240:rate=15:duration=10',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=10',
      '-shortest',
      videoPath,
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');

    const core = LocalCoreService();
    final outPath = '${dir.path}/out.mp4';
    final plan = core.exportPlan(
      [Clip(id: 'a', name: 'a', sourcePath: videoPath, sourceDuration: 10)],
      ExportSettings(
        width: 320,
        height: 240,
        fps: 15,
        audioTracks: [
          AudioTrack(
            id: 't1',
            name: '${loop.name} (bundled loop)',
            sourcePath: wavPath,
            volume: 0.5,
            loop: true,
            sourceDuration: loop.durationSeconds,
          ),
        ],
      ),
      outPath,
    );
    r = await Process.run(plan.first, ['-y', '-v', 'error', ...plan.skip(1)]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(await File(outPath).length(), greaterThan(10000));

    // Audio must be present and non-silent near the end (loop wrapped).
    r = await Process.run('ffmpeg', [
      '-v',
      'info',
      '-ss',
      '9',
      '-i',
      outPath,
      '-t',
      '1',
      '-af',
      'volumedetect',
      '-f',
      'null',
      '-',
    ]);
    final mean = RegExp(
      r'mean_volume: (-?[\d.]+) dB',
    ).firstMatch('${r.stderr}')?.group(1);
    expect(mean, isNotNull, reason: '${r.stderr}');
    expect(double.parse(mean!), greaterThan(-60));
  });
}
