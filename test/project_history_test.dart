/// v0.1.16: silent-clip export, caption burn-in, project save/load,
/// undo/redo. Includes a real FFmpeg smoke (silent + audio clip concat
/// with burned captions) skipped honestly without ffmpeg/ffprobe.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/ffmpeg_export_executor_io.dart';
import 'package:mm_cut/core/ffmpeg_tools.dart';
import 'package:mm_cut/core/media_import.dart';
import 'package:mm_cut/core/media_probe_io.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/core/project_store.dart';
import 'package:mm_cut/ui/editor_screen.dart';

Clip clip(String id, {bool hasAudio = true, double dur = 4}) => Clip(
  id: id,
  name: id,
  sourcePath: '/tmp/$id.mp4',
  sourceDuration: dur,
  hasAudio: hasAudio,
);

Uint8List box(String type, List<int> payload) {
  final size = 8 + payload.length;
  return Uint8List.fromList([
    (size >> 24) & 0xff,
    (size >> 16) & 0xff,
    (size >> 8) & 0xff,
    size & 0xff,
    ...type.codeUnits,
    ...payload,
  ]);
}

Uint8List hdlr(String handler) =>
    box('hdlr', [0, 0, 0, 0, 0, 0, 0, 0, ...handler.codeUnits, 0, 0, 0, 0]);

Uint8List syntheticMp4WithHandlers(List<String> handlers) {
  final mvhd = box('mvhd', [
    0, 0, 0, 0, // version/flags
    0, 0, 0, 0, 0, 0, 0, 0, // creation/modification
    0, 0, 2, 0x58, // timescale 600
    0, 0, 0x1c, 0x20, // duration 7200 = 12s
    ...List.filled(80, 0),
  ]);
  final traks = [
    for (final h in handlers) ...box('trak', box('mdia', hdlr(h))),
  ];
  final moov = box('moov', [...mvhd, ...traks]);
  final ftyp = box('ftyp', 'isom'.codeUnits);
  return Uint8List.fromList([...ftyp, ...moov]);
}

class FakeProjectStore implements ProjectStore {
  PickedProjectFile? toOpen;
  Uint8List? savedBytes;
  String? savedName;

  @override
  Future<PickedProjectFile?> pickProject() async => toOpen;

  @override
  Future<String?> saveProject(String suggestedName, Uint8List bytes) async {
    savedName = suggestedName;
    savedBytes = bytes;
    return '/tmp/$suggestedName';
  }
}

void main() {
  const core = LocalCoreService();

  group('silent-clip export plan', () {
    test('multi-clip: silent clip contributes anullsrc, no [i:a]', () {
      final plan = core.exportPlan(
        [clip('a'), clip('s', hasAudio: false)],
        const ExportSettings(width: 320, height: 240),
        'out.mp4',
      );
      final graph = plan[plan.indexOf('-filter_complex') + 1];
      expect(graph, contains('anullsrc=channel_layout=stereo'));
      expect(graph, contains('atrim=0:4.000'));
      expect(graph, isNot(contains('[1:a]')));
      expect(graph, contains('[0:a]'));
      expect(graph, contains('concat=n=2:v=1:a=1'));
    });

    test('single silent clip uses filter_complex + silence map', () {
      final plan = core.exportPlan(
        [clip('s', hasAudio: false, dur: 2)],
        const ExportSettings(width: 320, height: 240),
        'out.mp4',
      );
      expect(plan, contains('-filter_complex'));
      expect(plan.join(' '), contains('anullsrc'));
      expect(plan, contains('[a0]'));
      expect(plan, isNot(contains('concat')));
    });

    test('silent duration follows trim and speed', () {
      final c = clip('s', hasAudio: false, dur: 10)
        ..trimStart = 2
        ..trimEnd = 6
        ..speed = 2;
      final plan = core.exportPlan(
        [clip('a'), c],
        const ExportSettings(width: 320, height: 240),
        'out.mp4',
      );
      expect(plan.join(' '), contains('atrim=0:2.000'));
    });
  });

  group('caption burn-in plan', () {
    test('subtitles filter after concat, path escaped', () {
      final plan = core.exportPlan(
        [clip('a'), clip('b')],
        const ExportSettings(width: 320, height: 240, burnCaptions: true),
        'out.mp4',
        burnInSrtPath: r'C:\tmp\my caps.srt',
      );
      final graph = plan[plan.indexOf('-filter_complex') + 1];
      expect(graph, contains(r"subtitles=filename='C\:/tmp/my caps.srt'"));
      expect(graph, contains('force_style='));
      expect(plan, contains('[vout]'));
      expect(graph.indexOf('concat'), lessThan(graph.indexOf('subtitles')));
    });

    test('no burn-in when toggle off or path missing', () {
      final off = core.exportPlan(
        [clip('a'), clip('b')],
        const ExportSettings(width: 320, height: 240),
        'out.mp4',
        burnInSrtPath: '/tmp/c.srt',
      );
      expect(off.join(' '), isNot(contains('subtitles=')));
      final noPath = core.exportPlan(
        [clip('a'), clip('b')],
        const ExportSettings(width: 320, height: 240, burnCaptions: true),
        'out.mp4',
      );
      expect(noPath.join(' '), isNot(contains('subtitles=')));
    });
  });

  group('probe hasAudio', () {
    test('MP4 handler scan: video-only is silent, soun is audio', () {
      final silent = probeInfoFromBytes(syntheticMp4WithHandlers(['vide']));
      expect(silent.durationSeconds, 12);
      expect(silent.hasAudio, isFalse);
      expect(silent.hasVideo, isTrue);
      final withAudio = probeInfoFromBytes(
        syntheticMp4WithHandlers(['vide', 'soun']),
      );
      expect(withAudio.hasAudio, isTrue);
    });

    test('unknown bytes: hasAudio unknown, never guessed', () {
      final info = probeInfoFromBytes(Uint8List.fromList([1, 2, 3]));
      expect(info.durationSeconds, isNull);
      expect(info.hasAudio, isNull);
    });

    test('clipFromSource carries hasAudio, defaults true', () {
      final source = MediaSource(path: '/tmp/x.mp4');
      expect(
        clipFromSource(source, 5, id: 'x', hasAudio: false).hasAudio,
        isFalse,
      );
      expect(clipFromSource(source, 5, id: 'x').hasAudio, isTrue);
    });
  });

  group('project JSON', () {
    MmCutProject sample() => MmCutProject(
      clips: [
        clip('a')
          ..trimStart = 1
          ..speed = 1.5
          ..filter = FilterPreset.warm
          ..textOverlay = 'Hi',
        clip('s', hasAudio: false),
      ],
      cues: [CaptionCue(id: 'c1', start: 0, end: 2, text: 'Hello')],
      aspect: AspectPreset.wide,
      exportHeight: 1080,
      fitMode: FitMode.crop,
      burnCaptions: true,
      selectedIndex: 1,
    );

    test('round-trips clips, cues, settings', () {
      final decoded = MmCutProject.decode(sample().encode());
      expect(decoded.clips.length, 2);
      expect(decoded.clips[0].trimStart, 1);
      expect(decoded.clips[0].speed, 1.5);
      expect(decoded.clips[0].filter, FilterPreset.warm);
      expect(decoded.clips[0].textOverlay, 'Hi');
      expect(decoded.clips[1].hasAudio, isFalse);
      expect(decoded.cues.single.text, 'Hello');
      expect(decoded.aspect, AspectPreset.wide);
      expect(decoded.exportHeight, 1080);
      expect(decoded.fitMode, FitMode.crop);
      expect(decoded.burnCaptions, isTrue);
      expect(decoded.selectedIndex, 1);
    });

    test('rejects foreign/corrupt/empty files honestly', () {
      expect(() => MmCutProject.decode('nope'), throwsFormatException);
      expect(
        () => MmCutProject.decode('{"app":"other","version":1,"clips":[]}'),
        throwsFormatException,
      );
      expect(
        () => MmCutProject.decode('{"app":"mm-cut","version":99,"clips":[]}'),
        throwsFormatException,
      );
      // Empty clip list = valid blank project (home New project);
      // a missing clips list is still corrupt.
      expect(
        MmCutProject.decode('{"app":"mm-cut","version":1,"clips":[]}').clips,
        isEmpty,
      );
      expect(
        () => MmCutProject.decode('{"app":"mm-cut","version":1}'),
        throwsFormatException,
      );
    });
  });

  group('undo/redo history', () {
    test('record/undo/redo, redo branch dropped, dedupe, cap', () {
      final history = ProjectHistory(capacity: 3);
      MmCutProject named(String id) =>
          MmCutProject(clips: [clip(id)], cues: const []);
      history.record(named('a'));
      history.record(named('a')); // identical: ignored
      expect(history.length, 1);
      expect(history.canUndo, isFalse);
      history.record(named('b'));
      history.record(named('c'));
      expect(history.undo()!.clips.single.id, 'b');
      expect(history.undo()!.clips.single.id, 'a');
      expect(history.undo(), isNull);
      expect(history.redo()!.clips.single.id, 'b');
      history.record(named('d')); // drops redo branch (c)
      expect(history.canRedo, isFalse);
      expect(history.undo()!.clips.single.id, 'b');
      // Snapshots are deep copies: mutating a returned project does
      // not corrupt history.
      final snapshot = history.redo()!;
      snapshot.clips.single.speed = 4;
      expect(history.undo()!.clips.single.speed, 1);
    });
  });

  testWidgets('editor undo/redo + project save/open via fake store', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = FakeProjectStore();
    await tester.pumpWidget(
      MaterialApp(home: EditorScreen(projectStore: store)),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Add clip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add demo clip').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Demo clip 4'), findsWidgets);

    await tester.tap(find.byTooltip('Undo (Ctrl+Z)'));
    await tester.pump();
    expect(find.textContaining('Demo clip 4'), findsNothing);

    await tester.tap(find.byTooltip('Redo (Ctrl+Shift+Z)'));
    await tester.pump();
    expect(find.textContaining('Demo clip 4'), findsWidgets);

    await tester.tap(find.byTooltip('Save project (.mmcut.json)'));
    await tester.pump();
    expect(store.savedName, 'project.mmcut.json');
    final saved = MmCutProject.decode(utf8.decode(store.savedBytes!));
    expect(saved.clips.length, 4);
    expect(saved.cues.length, 2);

    store.toOpen = PickedProjectFile(
      name: 'opened.mmcut.json',
      bytes: utf8.encode(
        MmCutProject(clips: [clip('opened-clip')], cues: const []).encode(),
      ),
    );
    await tester.tap(find.byTooltip('Open project (.mmcut.json)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('opened-clip'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  // Real FFmpeg smoke: silent clip + audio clip concat, captions
  // burned in; output must have audio (silence inserted) and the
  // full duration.
  final locator = FfmpegLocator();
  final ffmpeg = locator.locate('ffmpeg');
  final ffprobe = locator.locate('ffprobe');
  test(
    'real FFmpeg: silent+audio concat with caption burn-in',
    () async {
      final temp = await Directory.systemTemp.createTemp('mmcut-silent');
      addTearDown(() => temp.delete(recursive: true));
      final silentInput = '${temp.path}/silent.mp4';
      final audioInput = '${temp.path}/audio.mp4';
      var gen = await Process.run(ffmpeg!, [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'testsrc2=size=320x240:rate=30:duration=2',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        silentInput,
      ]);
      expect(gen.exitCode, 0, reason: '${gen.stderr}');
      gen = await Process.run(ffmpeg, [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'testsrc2=size=320x240:rate=30:duration=2',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=2',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        '-c:a',
        'aac',
        '-shortest',
        audioInput,
      ]);
      expect(gen.exitCode, 0, reason: '${gen.stderr}');

      // Real probe must see the silent clip as silent.
      final probe = FfprobeMediaProbe(fallback: const IoMediaProbe());
      final silentInfo = await probe.probeInfo(MediaSource(path: silentInput));
      expect(silentInfo.hasAudio, isFalse);
      expect(silentInfo.durationSeconds, closeTo(2, 0.3));
      final audioInfo = await probe.probeInfo(MediaSource(path: audioInput));
      expect(audioInfo.hasAudio, isTrue);

      final srt = File('${temp.path}/caps.srt');
      await srt.writeAsString(
        core.captionsToSrt([
          CaptionCue(id: 'c1', start: 0, end: 2, text: 'Burned caption'),
        ]),
      );
      final output = '${temp.path}/export.mp4';
      final plan = core.exportPlan(
        [
          Clip(
            id: 's',
            name: 'silent',
            sourcePath: silentInput,
            sourceDuration: silentInfo.durationSeconds!,
            hasAudio: false,
          ),
          Clip(
            id: 'a',
            name: 'audio',
            sourcePath: audioInput,
            sourceDuration: audioInfo.durationSeconds!,
          ),
        ],
        const ExportSettings(width: 320, height: 240, burnCaptions: true),
        output,
        burnInSrtPath: srt.path,
      );
      final executor = ProcessFfmpegExportExecutor();
      final events = await executor.run(plan, totalDurationSeconds: 4).toList();
      expect(
        events.last.state,
        ExportState.completed,
        reason: events.map((e) => e.message).join('\n'),
      );
      final probeRun = await Process.run(ffprobe!, ffprobeArgs(output));
      final info = parseFfprobeJson(probeRun.stdout as String)!;
      expect(info.hasVideo, isTrue);
      expect(info.hasAudio, isTrue, reason: 'silence must be inserted');
      expect(info.durationSeconds, closeTo(4, 0.5));
    },
    skip: (ffmpeg == null || ffprobe == null)
        ? 'ffmpeg/ffprobe not installed on this machine'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
