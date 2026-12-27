/// v0.8.0 design-system verification: no overflow at phone /
/// landscape / tablet / desktop sizes, light + dark, text scale
/// 1.0 and 1.3, on home and editor; grouped toolbar navigation.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/core/project_library.dart';
import 'package:mm_cut/main.dart';
import 'package:mm_cut/ui/design_system.dart';
import 'package:mm_cut/ui/theme.dart';

MmCutApp _homeApp() {
  MmCutProject sample() => MmCutProject(
    clips: [
      Clip(
        id: 'c1',
        name: 'Intro',
        sourcePath: 'demo://intro',
        sourceDuration: 12,
      ),
    ],
    cues: const [],
  );
  return MmCutApp(
    homeModelManager: LocalModelManager(
      downloader: const UnavailableModelDownloader(),
      storage: InMemoryModelStorage(),
    ),
    projectLibrary: InMemoryProjectLibraryStore([
      ProjectEntry(
        id: 'a',
        name: 'My Vlog · ခရီးသွား အမှတ်တရ ရှည်ရှည်လေး',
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

Future<void> _pump(
  WidgetTester tester,
  Widget app,
  Size size,
  Brightness brightness,
  double textScale,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(app);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  const sizes = [
    Size(320, 640),
    Size(360, 740),
    Size(390, 844),
    Size(844, 390),
    Size(800, 1280),
    Size(1280, 800),
  ];
  for (final size in sizes) {
    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('home no overflow $size $brightness x$scale', (
          tester,
        ) async {
          await _pump(tester, _homeApp(), size, brightness, scale);
          expect(find.textContaining('New project'), findsWidgets);
          expect(tester.takeException(), isNull);
        });
        testWidgets('editor no overflow $size $brightness x$scale', (
          tester,
        ) async {
          await _pump(tester, const MmCutApp(), size, brightness, scale);
          expect(find.text('Timeline'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('grouped toolbar: Edit/Text/Audio/AI/Export', (tester) async {
    await _pump(
      tester,
      const MmCutApp(),
      const Size(390, 844),
      Brightness.dark,
      1,
    );
    for (final label in ['Edit', 'Text', 'Audio', 'AI', 'Export']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    await tester.tap(find.text('Audio').last);
    await tester.pump();
    expect(find.textContaining('Music & voice'), findsWidgets);
    await tester.tap(find.text('AI').last);
    await tester.pump();
    // AI sub-tabs.
    expect(find.text('Auto Caption'), findsWidgets);
    expect(find.text('AI Remove'), findsOneWidget);
    expect(find.text('AI Voice'), findsOneWidget);
    await tester.tap(find.text('AI Voice'));
    await tester.pump();
    expect(find.textContaining('AI voice (Burmese + English)'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home search filters projects', (tester) async {
    await _pump(tester, _homeApp(), const Size(390, 844), Brightness.dark, 1);
    await tester.scrollUntilVisible(
      find.byKey(const Key('project-search')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byKey(const Key('project-search')), 'TikTok');
    await tester.pump();
    expect(find.textContaining('1 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 editor: redo + export + timeline overflow', (tester) async {
    await _pump(
      tester,
      const MmCutApp(),
      const Size(320, 640),
      Brightness.dark,
      1.3,
    );
    expect(find.byTooltip('Undo (Ctrl+Z)'), findsOneWidget);
    expect(find.byTooltip('Redo (Ctrl+Shift+Z)'), findsOneWidget);
    expect(find.byTooltip('Export video · ထုတ်ယူရန်'), findsOneWidget);
    expect(find.byTooltip('More timeline tools · နောက်ထပ်'), findsOneWidget);
    expect(find.text('Selected clip'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home order: hero, templates, projects before AI pack', (
    tester,
  ) async {
    await _pump(tester, _homeApp(), const Size(390, 844), Brightness.dark, 1);
    final heroY = tester.getTopLeft(find.textContaining('New project')).dy;
    final templatesY = tester.getTopLeft(find.textContaining('Templates ·')).dy;
    expect(heroY, lessThan(templatesY));
    expect(find.textContaining('Create a video'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('design tokens + AA contrast pairs', () {
    expect(MmSpace.touch, greaterThanOrEqualTo(48));
    expect(MmBreakpoints.isCompact(320), isTrue);
    expect(MmBreakpoints.isCompact(390), isFalse);
    expect(MmBreakpoints.panelWidth(844), 300);
    expect(MmBreakpoints.panelWidth(1280), 400);
    double lum(Color c) => c.computeLuminance();
    double ratio(Color a, Color b) {
      final (hi, lo) = lum(a) > lum(b) ? (lum(a), lum(b)) : (lum(b), lum(a));
      return (hi + 0.05) / (lo + 0.05);
    }

    for (final theme in [MmCutTheme.dark(), MmCutTheme.light()]) {
      final s = theme.colorScheme;
      expect(ratio(s.onSurface, s.surface), greaterThan(4.5));
      expect(ratio(s.onSurfaceVariant, s.surface), greaterThan(4.5));
      expect(ratio(s.onPrimary, s.primary), greaterThan(4.5));
      expect(ratio(s.primary, s.surface), greaterThan(3.0));
    }
  });
}
