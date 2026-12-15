import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/main.dart';

Future<void> pumpAt(
  WidgetTester tester,
  Size size,
  Brightness brightness,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.pumpWidget(const MmCutApp());
  await tester.pump();
}

void main() {
  testWidgets('editor renders at phone size, light', (tester) async {
    await pumpAt(tester, const Size(390, 844), Brightness.light);
    expect(find.text('Mm Cut'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.textContaining('Demo clip 1'), findsWidgets);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('editor renders at desktop size, dark', (tester) async {
    await pumpAt(tester, const Size(1280, 800), Brightness.dark);
    expect(find.text('Mm Cut'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Selected clip'), findsOneWidget);
  });

  testWidgets('editor renders phone dark + desktop light too', (tester) async {
    await pumpAt(tester, const Size(390, 844), Brightness.dark);
    expect(find.text('Timeline'), findsOneWidget);
    await pumpAt(tester, const Size(1280, 800), Brightness.light);
    expect(find.text('Selected clip'), findsOneWidget);
  });

  testWidgets('landscape phone and short portrait do not overflow', (
    tester,
  ) async {
    await pumpAt(tester, const Size(844, 390), Brightness.light);
    expect(find.text('Timeline'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await pumpAt(tester, const Size(390, 500), Brightness.dark);
    expect(find.text('Timeline'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('many clips scroll instead of overflowing', (tester) async {
    await pumpAt(tester, const Size(390, 844), Brightness.light);
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.byTooltip('Add clip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add demo clip').last);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Demo clip'), findsWidgets);
  });

  testWidgets('AI panel shows honest model status', (tester) async {
    await pumpAt(tester, const Size(1280, 800), Brightness.light);
    await tester.ensureVisible(find.text('Auto Caption'));
    await tester.pump();
    await tester.tap(find.text('Auto Caption'));
    await tester.pump();
    expect(find.text('Model not installed yet'), findsOneWidget);
    expect(find.textContaining('no API'), findsWidgets);
  });

  testWidgets('split adds a clip to the timeline', (tester) async {
    await pumpAt(tester, const Size(1280, 800), Brightness.light);
    // Move playhead inside first clip via the timeline slider.
    final slider = find.byKey(const Key('playhead-slider'));
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.left + rect.width * 0.15, rect.center.dy));
    await tester.pump();
    await tester.tap(find.byTooltip('Split at playhead'));
    await tester.pump();
    expect(find.textContaining('(2)'), findsWidgets);
  });

  testWidgets('captions panel lists cues and SRT preview', (tester) async {
    await pumpAt(tester, const Size(1280, 800), Brightness.light);
    await tester.ensureVisible(find.text('Captions'));
    await tester.pump();
    await tester.tap(find.text('Captions'));
    await tester.pump();
    expect(find.text('Caption cues'), findsOneWidget);
    expect(find.textContaining('00:00:00,000'), findsOneWidget);
  });

  testWidgets('export panel states no watermark', (tester) async {
    await pumpAt(tester, const Size(1280, 800), Brightness.light);
    await tester.ensureVisible(find.text('Export'));
    await tester.pump();
    await tester.tap(find.text('Export'));
    await tester.pump();
    expect(find.textContaining('Watermark: never'), findsOneWidget);
    expect(find.textContaining('ffmpeg'), findsWidgets);
  });
}
