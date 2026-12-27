/// v0.7.0: export quality (2160 tier/fps/auto bitrate), SRT import,
/// audio EQ + loudnorm, PIP overlay, chroma/mask background
/// compositing, project JSON round-trip, bridge routing, Android
/// filter adaptation, and export/captions panel overflow checks.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/bridge_core_service.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/ffmpeg_tools.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/ui/editor_screen.dart';
import 'package:mm_cut/ui/theme.dart';

Clip clip({
  String id = 'c1',
  String path = '/tmp/a.mp4',
  ChromaKeyPreset chroma = ChromaKeyPreset.none,
  MaskShape mask = MaskShape.none,
  String backgroundPath = '',
}) => Clip(
  id: id,
  name: '$id.mp4',
  sourcePath: path,
  sourceDuration: 10,
  chromaKey: chroma,
  maskShape: mask,
  backgroundPath: backgroundPath,
);

class _FakeRustAdapter implements RustBridgeAdapter {
  int exportCalls = 0;
  @override
  Future<String> coreVersion() async => '9.9.9-rust';
  @override
  Future<double> totalDuration(List<Clip> clips) async => 4242;
  @override
  Future<List<Clip>> splitAt(List<Clip> clips, double t) async => clips;
  @override
  Future<({double start, double end})> trimWindow(
    Clip clip,
    double start,
    double end,
  ) async => (start: start, end: end);
  @override
  Future<String> makeSrt(List<CaptionCue> cues) async => 'RUST-SRT';
  @override
  Future<List<String>> makeExportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath, {
    String? burnInSrtPath,
  }) async {
    exportCalls++;
    return ['rust-ffmpeg', outputPath];
  }
}

void main() {
  const core = LocalCoreService();

  group('export quality settingsFor', () {
    test('bitrate auto-scales with pixels x fps, clamped sane', () {
      final p720 = settingsFor(AspectPreset.wide, 720);
      expect((p720.width, p720.height), (1280, 720));
      expect(p720.videoBitrateKbps, inInclusiveRange(4000, 5500));
      final p1080 = settingsFor(AspectPreset.wide, 1080);
      expect((p1080.width, p1080.height), (1920, 1080));
      expect(p1080.videoBitrateKbps, inInclusiveRange(8000, 12000));
      final p1080at60 = settingsFor(AspectPreset.wide, 1080, fps: 60);
      expect(p1080at60.fps, 60);
      expect(p1080at60.videoBitrateKbps, greaterThan(p1080.videoBitrateKbps));
      final p2160 = settingsFor(AspectPreset.wide, 2160, fps: 60);
      expect((p2160.width, p2160.height), (3840, 2160));
      expect(p2160.videoBitrateKbps, greaterThan(p1080at60.videoBitrateKbps));
      expect(p2160.videoBitrateKbps, lessThanOrEqualTo(60000));
      // Vertical 2160 tier is labelled by actual dims, not "4K".
      final v2160 = settingsFor(AspectPreset.vertical, 2160);
      expect(v2160.height, 2160);
      expect(v2160.width, 1214);
      expect(settingsFor(AspectPreset.wide, 1080, fps: 24).fps, 24);
    });

    test('exportPlan carries fps/scale/bitrate', () {
      final settings = settingsFor(AspectPreset.wide, 720, fps: 60);
      final plan = core.exportPlan([clip()], settings, 'out.mp4');
      final joined = plan.join(' ');
      expect(joined, contains('scale=1280:720'));
      expect(joined, contains('fps=60'));
      expect(plan, contains('-r'));
      expect(plan[plan.indexOf('-r') + 1], '60');
      expect(joined, contains('${settings.videoBitrateKbps}k'));
    });
  });

  group('parseSrt', () {
    test('BOM, CRLF, numbering, tags, multiline, sorted', () {
      final cues = parseSrt(
        '\uFEFF2\r\n00:00:05,000 --> 00:00:07,500\r\n'
        '<i>Second</i> line\r\nstill second\r\n\r\n'
        '1\r\n00:00:01.000 --> 00:00:03.000\r\n'
        '{\\an8}First &amp; foremost\r\n',
      );
      expect(cues.length, 2);
      expect(cues[0].text, 'First & foremost');
      expect(cues[0].start, 1);
      expect(cues[0].end, 3);
      expect(cues[1].text, 'Second line\nstill second');
      expect(cues[1].end, 7.5);
      expect(cues.map((c) => c.id), ['srt-1', 'srt-2']);
    });

    test('numbering optional, MM:SS times, end<=start fixed', () {
      final cues = parseSrt(
        '00:01,500 --> 00:01,500\nSame instant\n\n'
        '00:02,000 --> 00:01,000 X1:10 X2:20\nBackwards\n',
      );
      expect(cues.length, 2);
      expect(cues[0].start, 1.5);
      expect(cues[0].end, 2.0);
      expect(cues[1].start, 2);
      expect(cues[1].end, 2.5);
    });

    test('invalid blocks skipped, empty input is empty', () {
      expect(parseSrt(''), isEmpty);
      expect(parseSrt('   \n\nnot srt at all'), isEmpty);
      final cues = parseSrt(
        'garbage block\nno timing here\n\n'
        '3\n00:99:00,000 --> 00:99:02,000\nBad minutes\n\n'
        '4\n00:00:01,000 --> 00:00:02,000\n\n'
        '5\n00:00:03,000 --> 00:00:04,000\nKept\n',
      );
      expect(cues.length, 1);
      expect(cues.single.text, 'Kept');
    });

    test('round-trips through captionsToSrt', () {
      final srt = core.captionsToSrt([
        CaptionCue(id: 'a', start: 0, end: 2, text: 'မင်္ဂလာပါ'),
        CaptionCue(id: 'b', start: 2.5, end: 4, text: 'Hello'),
      ]);
      final back = parseSrt(srt);
      expect(back.map((c) => c.text), ['မင်္ဂလာပါ', 'Hello']);
      expect(back[1].start, 2.5);
    });
  });

  group('audio EQ + loudnorm', () {
    test('single clip forces complex with equalizer + loudnorm', () {
      final plan = core.exportPlan(
        [clip()],
        const ExportSettings(
          width: 640,
          height: 360,
          audioEq: AudioEqPreset.bassBoost,
          loudnorm: true,
        ),
        'out.mp4',
      );
      final joined = plan.join(' ');
      expect(plan, contains('-filter_complex'));
      expect(joined, contains('equalizer=f=80'));
      expect(joined, contains('loudnorm=I=-14:TP=-1.5:LRA=11'));
      // EQ before loudnorm in the final chain.
      expect(
        joined.indexOf('equalizer='),
        lessThan(joined.indexOf('loudnorm=')),
      );
      expect(joined, contains('[afinal]'));
    });

    test('each preset has bands; none + no loudnorm stays simple', () {
      for (final preset in AudioEqPreset.values.skip(1)) {
        expect(audioEqFilterChain(preset), contains('equalizer=f='));
      }
      expect(audioEqFilterChain(AudioEqPreset.none), isEmpty);
      final plan = core.exportPlan(
        [clip()],
        const ExportSettings(width: 640, height: 360),
        'out.mp4',
      );
      expect(plan, contains('-vf'));
      expect(plan.join(' '), isNot(contains('loudnorm')));
    });

    test('EQ applies after music mix too', () {
      final plan = core.exportPlan(
        [clip()],
        ExportSettings(
          width: 640,
          height: 360,
          audioEq: AudioEqPreset.voice,
          audioTracks: [
            AudioTrack(id: 'm', name: 'm', sourcePath: '/tmp/m.mp3'),
          ],
        ),
        'out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains('amix='));
      expect(joined.indexOf('amix='), lessThan(joined.indexOf('equalizer=')));
    });
  });

  group('PIP overlay', () {
    test('image overlay input, scale, position, enable window', () {
      final plan = core.exportPlan(
        [clip()],
        const ExportSettings(
          width: 1280,
          height: 720,
          overlayPath: '/tmp/logo.png',
          overlayPosition: OverlayPosition.topRight,
          overlayScale: 0.25,
          overlayStart: 2,
          overlayDuration: 3,
        ),
        'out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains('-loop 1'));
      expect(joined, contains('/tmp/logo.png'));
      // 25% of 1280 = 320 wide.
      expect(joined, contains('scale=320:-2'));
      expect(joined, contains('overlay=x=W-w-38:y=38'));
      expect(joined, contains('format=auto:shortest=1'));
      expect(joined, contains("enable='between(t\\,2.000\\,5.000)'"));
      expect(joined, contains('setpts=PTS-STARTPTS+2.000/TB'));
    });

    test('video overlay loops; duration 0 runs to end; scale clamped', () {
      final plan = core.exportPlan(
        [clip()],
        const ExportSettings(
          width: 640,
          height: 360,
          overlayPath: '/tmp/pip.mp4',
          overlayScale: 0.9, // clamped to 0.5 -> 320
          overlayStart: 1,
        ),
        'out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains('-stream_loop -1 -i /tmp/pip.mp4'));
      expect(joined, contains('scale=320:-2'));
      expect(joined, contains("between(t\\,1.000\\,10.000)"));
    });

    test('overlay starting after timeline end is dropped', () {
      final plan = core.exportPlan(
        [clip()],
        const ExportSettings(
          width: 640,
          height: 360,
          overlayPath: '/tmp/logo.png',
          overlayStart: 99,
        ),
        'out.mp4',
      );
      expect(plan.join(' '), isNot(contains('logo.png')));
    });
  });

  group('chroma/mask background compositing', () {
    test('chroma over bg image: alpha kept, overlay, not black', () {
      final plan = core.exportPlan(
        [clip(chroma: ChromaKeyPreset.green, backgroundPath: '/tmp/bg.jpg')],
        const ExportSettings(width: 640, height: 360, fps: 30),
        'out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains('-loop 1'));
      expect(joined, contains('/tmp/bg.jpg'));
      expect(joined, contains('chromakey=0x00FF00'));
      expect(joined, contains('[bg0][fg0]overlay=0:0'));
      // Foreground chain ends yuva420p (alpha kept), bg scaled/cropped.
      expect(joined, contains('format=yuva420p[fg0]'));
      expect(
        joined,
        contains('[1:v]scale=640:360:force_original_aspect_ratio=increase'),
      );
      expect(joined, contains('crop=640:360'));
    });

    test('mask over bg video loops bg input', () {
      final plan = core.exportPlan(
        [clip(mask: MaskShape.circle, backgroundPath: '/tmp/bg.mp4')],
        const ExportSettings(width: 640, height: 360),
        'out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains('-stream_loop -1 -i /tmp/bg.mp4'));
      expect(joined, contains('[bg0][fg0]overlay=0:0'));
      expect(joined, contains('geq='));
    });

    test('chroma without bg keeps v0.6 black behaviour', () {
      final plan = core.exportPlan(
        [clip(chroma: ChromaKeyPreset.blue)],
        const ExportSettings(width: 640, height: 360),
        'out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains('despill=type=blue,format=yuv420p'));
      expect(joined, isNot(contains('[bg0]')));
    });

    test('bg without chroma/mask is ignored', () {
      final plan = core.exportPlan(
        [clip(backgroundPath: '/tmp/bg.jpg')],
        const ExportSettings(width: 640, height: 360),
        'out.mp4',
      );
      expect(plan.join(' '), isNot(contains('bg.jpg')));
    });

    test('input indexing: clips, bg, overlay, then audio tracks', () {
      final plan = core.exportPlan(
        [
          clip(
            id: 'c1',
            chroma: ChromaKeyPreset.green,
            backgroundPath: '/tmp/bg.jpg',
          ),
          clip(id: 'c2', path: '/tmp/b.mp4'),
        ],
        ExportSettings(
          width: 640,
          height: 360,
          overlayPath: '/tmp/logo.png',
          audioTracks: [
            AudioTrack(id: 'm', name: 'm', sourcePath: '/tmp/m.mp3'),
          ],
        ),
        'out.mp4',
      );
      final joined = plan.join(' ');
      // Inputs: 0,1 clips; 2 bg; 3 overlay; 4 music track.
      expect(joined, contains('[2:v]scale=640:360'));
      expect(joined, contains('[3:v]scale=160:-2'));
      expect(joined, contains('[4:a]aresample=48000'));
      final inputs = [
        for (var i = 0; i < plan.length; i++)
          if (plan[i] == '-i') plan[i + 1],
      ];
      expect(inputs, [
        '/tmp/a.mp4',
        '/tmp/b.mp4',
        '/tmp/bg.jpg',
        '/tmp/logo.png',
        '/tmp/m.mp3',
      ]);
    });
  });

  test('project JSON round-trip v0.7 fields + old JSON defaults', () {
    final project = MmCutProject(
      clips: [
        clip(
          chroma: ChromaKeyPreset.green,
          mask: MaskShape.rounded,
          backgroundPath: '/tmp/bg.jpg',
        ),
      ],
      cues: const [],
      exportHeight: 2160,
      exportFps: 60,
      audioEq: AudioEqPreset.bright,
      loudnorm: true,
      overlayPath: '/tmp/logo.png',
      overlayPosition: OverlayPosition.topLeft,
      overlayScale: 0.4,
      overlayStart: 1.5,
      overlayDuration: 4,
    );
    final back = MmCutProject.decode(project.encode());
    expect(back.exportHeight, 2160);
    expect(back.exportFps, 60);
    expect(back.audioEq, AudioEqPreset.bright);
    expect(back.loudnorm, isTrue);
    expect(back.overlayPath, '/tmp/logo.png');
    expect(back.overlayPosition, OverlayPosition.topLeft);
    expect(back.overlayScale, 0.4);
    expect(back.overlayStart, 1.5);
    expect(back.overlayDuration, 4);
    expect(back.clips.single.backgroundPath, '/tmp/bg.jpg');
    // copy() preserves them too (undo/redo snapshots).
    expect(project.copy().overlayPath, '/tmp/logo.png');
    expect(project.copy().clips.single.backgroundPath, '/tmp/bg.jpg');

    // Pre-v0.7 project JSON: new fields absent -> defaults.
    final old = MmCutProject.decode(
      '{"app":"mm-cut","version":1,"clips":[{"id":"c","name":"c",'
      '"sourcePath":"/tmp/a.mp4","sourceDuration":5}],"cues":[]}',
    );
    expect(old.exportFps, 30);
    expect(old.audioEq, AudioEqPreset.none);
    expect(old.loudnorm, isFalse);
    expect(old.overlayPath, '');
    expect(old.clips.single.backgroundPath, '');
  });

  test('bridge routes v0.7 features to Dart core, not Rust plan', () async {
    final fake = _FakeRustAdapter();
    final gateway = BridgeCoreService(adapter: fake);
    final plan = await gateway.exportPlan(
      [clip(chroma: ChromaKeyPreset.green, backgroundPath: '/tmp/bg.jpg')],
      const ExportSettings(
        width: 640,
        height: 360,
        audioEq: AudioEqPreset.voice,
        loudnorm: true,
        overlayPath: '/tmp/logo.png',
      ),
      'out.mp4',
    );
    expect(fake.exportCalls, 0);
    expect(plan.first, 'ffmpeg');
    expect(plan.join(' '), contains('loudnorm='));
    expect(plan.join(' '), contains('[bg0][fg0]overlay'));
  });

  test('Android filter adaptation keeps new core filters', () {
    final plan = core.exportPlan(
      [
        clip(chroma: ChromaKeyPreset.green, backgroundPath: '/tmp/bg.jpg')
          ..textOverlay = 'Hi',
      ],
      const ExportSettings(
        width: 640,
        height: 360,
        audioEq: AudioEqPreset.bassBoost,
        loudnorm: true,
        overlayPath: '/tmp/logo.png',
        overlayStart: 1,
        overlayDuration: 2,
      ),
      'out.mp4',
    );
    // Bundled LGPL Android build: no drawtext/subtitles, core rest.
    final adapted = adaptArgsForFilters(plan, {
      'scale',
      'crop',
      'overlay',
      'chromakey',
      'despill',
      'equalizer',
      'loudnorm',
      'format',
      'fps',
    });
    final joined = adapted.args.join(' ');
    expect(adapted.dropped, contains('drawtext'));
    expect(joined, isNot(contains('drawtext')));
    expect(joined, contains('chromakey='));
    expect(joined, contains('despill='));
    expect(joined, contains('overlay=0:0'));
    expect(joined, contains('equalizer='));
    expect(joined, contains('loudnorm='));
    expect(joined, contains("between(t\\,1.000\\,3.000)"));
  });

  group('panels (overflow + SRT import UI)', () {
    Future<void> pumpEditor(
      WidgetTester tester, {
      Size size = const Size(390, 844),
      Brightness brightness = Brightness.dark,
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: brightness == Brightness.dark
              ? MmCutTheme.dark()
              : MmCutTheme.light(),
          home: EditorScreen(
            initialProject: MmCutProject(
              clips: [
                Clip(
                  id: 'c1',
                  name: 'Main clip',
                  sourcePath: 'demo://main',
                  sourceDuration: 10,
                ),
              ],
              cues: [CaptionCue(id: 'cue-1', start: 0, end: 2, text: 'Hi')],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('export panel: tiers/fps/EQ/PIP, no overflow phone', (
      tester,
    ) async {
      await pumpEditor(tester);
      await tester.tap(find.text('Export').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('export-height-2160')), findsOneWidget);
      expect(find.text('1214×2160'), findsOneWidget);
      expect(find.byKey(const Key('export-fps-60')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('export-eq-voice')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('export-loudnorm')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('overlay-scale-slider')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('overlay-pick-photo')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('export panel no overflow 360 light textScale 1.3', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        size: const Size(360, 740),
        brightness: Brightness.light,
        textScale: 1.3,
      );
      await tester.tap(find.text('Export').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('overlay-duration-slider')),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('SRT import dialog appends and reports count', (tester) async {
      await pumpEditor(tester);
      await tester.tap(find.text('Text').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('srt-import')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('srt-import-field')),
        '1\n00:00:03,000 --> 00:00:05,000\nImported cue\n',
      );
      await tester.tap(find.byKey(const Key('srt-import-append')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Imported 1 SRT cues'), findsWidgets);
      expect(find.text('Imported cue'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SRT import invalid paste shows error, imports nothing', (
      tester,
    ) async {
      await pumpEditor(tester);
      await tester.tap(find.text('Text').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('srt-import')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('srt-import-field')),
        'not an srt',
      );
      await tester.tap(find.byKey(const Key('srt-import-append')));
      await tester.pumpAndSettle();
      expect(find.textContaining('No valid SRT cues'), findsOneWidget);
      // Dialog still open; cancel leaves the original cue only.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      // Preview caption + cue tile; no imported cue was added.
      expect(find.text('Hi'), findsWidgets);
      expect(find.textContaining('Imported'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
