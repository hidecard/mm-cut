import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/core/project_library.dart';
import 'package:mm_cut/main.dart';
import 'package:mm_cut/core/diagnostics.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/ui/diagnostics_screen.dart';
import 'package:mm_cut/ui/editor_screen.dart';
import 'package:mm_cut/ui/theme.dart';
import 'package:mm_cut/core/update_check.dart';

Future<void> pumpAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MmCutApp());
  await tester.pump();
}

Future<void> loadRealFonts() async {
  final home = Platform.environment['HOME'] ?? '';
  Future<void> load(String family, List<(String, FontWeight)> paths) async {
    final loader = FontLoader(family);
    for (final (path, _) in paths) {
      final bytes = await File(path).readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  final fonts = '$home/flutter/bin/cache/artifacts/material_fonts';
  await load('Roboto', [
    ('$fonts/Roboto-Regular.ttf', FontWeight.w400),
    ('$fonts/Roboto-Medium.ttf', FontWeight.w500),
    ('$fonts/Roboto-Medium.ttf', FontWeight.w600),
    ('$fonts/Roboto-Bold.ttf', FontWeight.w700),
    ('$fonts/Roboto-Black.ttf', FontWeight.w800),
  ]);
  await load('MaterialIcons', [
    ('$fonts/MaterialIcons-Regular.otf', FontWeight.w400),
  ]);
  await load('Noto Sans Myanmar', [
    (
      '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Regular.ttf',
      FontWeight.w400,
    ),
  ]);
}

class _FakeUpdateFetcher implements UpdateFetcher {
  @override
  Future<String?> fetchLatestReleaseJson() async =>
      '{"tag_name":"v9.9.9","html_url":"https://github.com/hidecard/mm-cut/releases/tag/v9.9.9","assets":[{"name":"mm-cut-android-v9.9.9.apk","browser_download_url":"https://example.com/app.apk"}]}';
}

MmCutApp homeApp({bool withUpdate = false}) {
  MmCutProject sample() => MmCutProject(
    clips: [
      Clip(
        id: 'c1',
        name: 'Intro',
        sourcePath: 'demo://intro',
        sourceDuration: 12,
      ),
      Clip(
        id: 'c2',
        name: 'Main',
        sourcePath: 'demo://main',
        sourceDuration: 20,
      ),
    ],
    cues: const [],
  );
  return MmCutApp(
    updateChecker: withUpdate
        ? UpdateChecker(
            fetcher: _FakeUpdateFetcher(),
            settings: InMemoryUpdateSettingsStore(),
          )
        : null,
    homeModelManager: LocalModelManager(
      downloader: const UnavailableModelDownloader(),
      storage: InMemoryModelStorage(),
    ),
    projectLibrary: InMemoryProjectLibraryStore([
      ProjectEntry(
        id: 'a',
        name: 'My Vlog · ခရီးသွား',
        updatedAtMs: 1765800000000,
        projectJson: sample().encode(),
      ),
      ProjectEntry(
        id: 'b',
        name: 'TikTok Captions',
        updatedAtMs: 1765700000000,
        projectJson: sample().encode(),
      ),
    ]),
  );
}

Future<void> pumpHomeAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(homeApp());
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadRealFonts);
  testWidgets('ui home phone dark', (tester) async {
    await pumpHomeAt(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-home-phone-dark.png'),
    );
  });
  testWidgets('ui home phone light', (tester) async {
    await pumpHomeAt(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-home-phone-light.png'),
    );
  });
  testWidgets('ui home update phone dark', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(homeApp(withUpdate: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('Update v9.9.9'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-home-update-phone-dark.png'),
    );
  });
  testWidgets('ui home update phone light', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(homeApp(withUpdate: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Update v9.9.9'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-home-update-phone-light.png'),
    );
  });
  testWidgets('ui phone dark', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-dark.png'),
    );
  });
  testWidgets('ui phone light', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-light.png'),
    );
  });
  testWidgets('ui home phone 320 dark', (tester) async {
    await pumpHomeAt(tester, const Size(320, 640));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-home-phone320-dark.png'),
    );
  });
  testWidgets('ui phone 320 dark no overlap', (tester) async {
    await pumpAt(tester, const Size(320, 640));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone320-dark.png'),
    );
  });
  testWidgets('ui phone 360 dark no overlap', (tester) async {
    await pumpAt(tester, const Size(360, 740));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone360-dark.png'),
    );
  });
  testWidgets('ui phone panel open (auto captions)', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    await tester.tap(find.text('AI'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-panel.png'),
    );
  });
  for (final light in [false, true]) {
    testWidgets('ui phone ai voice fx ${light ? 'light' : 'dark'}', (
      tester,
    ) async {
      await pumpAt(tester, const Size(390, 844));
      if (light) {
        await tester.tap(find.byTooltip('Switch to light theme'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI Voice'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('voice-speed-slider')),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('voice-speed-slider')), findsOneWidget);
      expect(find.byKey(const Key('voice-pitch-slider')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MmCutApp),
        matchesGoldenFile(
          '../docs/ui-preview/ui-phone-voice-fx-'
          '${light ? 'light' : 'dark'}.png',
        ),
      );
    });
  }
  testWidgets('ui phone export presets', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    await tester.tap(find.text('Export').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('TikTok / Reels'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-export.png'),
    );
  });
  testWidgets('ui phone audio voiceover beats', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: MmCutTheme.dark(),
        home: EditorScreen(
          initialProject: MmCutProject(
            clips: [
              Clip(
                id: 'c1',
                name: 'Main clip',
                sourcePath: 'demo://main',
                sourceDuration: 12,
              ),
            ],
            cues: const [],
            audioTracks: [
              AudioTrack(
                id: 'm1',
                name: 'Upbeat Pluck (bundled loop)',
                sourcePath: '/tmp/loop.wav',
                sourceDuration: 8,
                beatMarkers: const [0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('voiceover-record')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('voiceover-record'))),
      alignment: 0.25,
    );
    await tester.pumpAndSettle();
    expect(find.text('Record voiceover'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-audio.png'),
    );
  });
  testWidgets('ui phone transition blend', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: MmCutTheme.dark(),
        home: EditorScreen(
          initialProject: MmCutProject(
            clips: [
              Clip(
                id: 'c1',
                name: 'Intro',
                sourcePath: 'demo://intro',
                sourceDuration: 4,
                trimEnd: 4,
              ),
              Clip(
                id: 'c2',
                name: 'Main',
                sourcePath: 'demo://main',
                sourceDuration: 4,
                trimEnd: 4,
                transitionIn: TransitionType.fade,
                transitionDuration: 2,
              ),
            ],
            cues: const [],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Play'));
    await tester.pump();
    // Playhead 3.0s: mid-overlap, incoming at ~50% opacity.
    await tester.pump(const Duration(seconds: 3));
    expect(
      find.byKey(const Key('preview-transition-incoming')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-transition.png'),
    );
    await tester.tap(find.text('Pause'));
    await tester.pump();
  });
  testWidgets('ui help phone dark', (tester) async {
    await pumpHomeAt(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Help · သုံးနည်း'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-help-phone-dark.png'),
    );
  });
  testWidgets('ui diagnostics phone dark', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: MmCutTheme.dark(),
        home: DiagnosticsScreen(
          modelManager: LocalModelManager(
            downloader: const UnavailableModelDownloader(),
            storage: InMemoryModelStorage(),
          ),
          reportRunner: () async => DiagnosticsReport(
            generatedAt: DateTime.utc(2026, 12, 16),
            checks: const [
              DiagnosticCheck(name: 'Platform', ok: true, detail: 'android'),
              DiagnosticCheck(
                name: 'FFmpeg',
                ok: true,
                detail: 'libffmpeg.so · exit 0 · ffmpeg version 7.1.1',
              ),
              DiagnosticCheck(
                name: 'TTS runner (ONNX)',
                ok: true,
                detail: 'libmm_cut_tts.so · exit 2 · usage: mm-cut-tts',
              ),
              DiagnosticCheck(
                name: 'Model freecoco-asr-fp16',
                ok: false,
                detail: 'not installed (39 MB download)',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/ui-preview/ui-diagnostics-phone-dark.png'),
    );
  });

  testWidgets('ui home desktop dark', (tester) async {
    await pumpHomeAt(tester, const Size(1280, 800));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-home-desktop-dark.png'),
    );
  });
  testWidgets('ui home desktop light', (tester) async {
    await pumpHomeAt(tester, const Size(1280, 800));
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-home-desktop-light.png'),
    );
  });
  testWidgets('ui phone panel light', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-panel-light.png'),
    );
  });
  testWidgets('ui tablet editor dark', (tester) async {
    await pumpAt(tester, const Size(800, 1280));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-tablet-dark.png'),
    );
  });
  testWidgets('ui help phone light', (tester) async {
    await pumpHomeAt(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Help · သုံးနည်း'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-help-phone-light.png'),
    );
  });
  testWidgets('ui landscape no overlap', (tester) async {
    await pumpAt(tester, const Size(844, 390));
    expect(tester.takeException(), isNull);
  });
  testWidgets('ui desktop dark', (tester) async {
    await pumpAt(tester, const Size(1280, 800));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-desktop-dark.png'),
    );
  });
  testWidgets('ui desktop light', (tester) async {
    await pumpAt(tester, const Size(1280, 800));
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-desktop-light.png'),
    );
  });
}
