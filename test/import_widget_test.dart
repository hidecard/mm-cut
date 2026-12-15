import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/media_import.dart';
import 'package:mm_cut/ui/editor_screen.dart';

class FakePicker extends MediaPicker {
  FakePicker(this.source);
  final MediaSource? source;
  @override
  Future<MediaSource?> pickVideo() async => source;
}

class FakeProbe extends MediaProbe {
  FakeProbe(this.duration);
  final double? duration;
  @override
  Future<double?> probeDurationSeconds(MediaSource source) async => duration;
}

Future<void> pumpEditor(
  WidgetTester tester, {
  required MediaPicker picker,
  required MediaProbe probe,
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: EditorScreen(mediaPicker: picker, mediaProbe: probe),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('import adds clip when real duration is probed', (tester) async {
    await pumpEditor(
      tester,
      picker: FakePicker(MediaSource(path: '/tmp/holiday.mp4')),
      probe: FakeProbe(42),
    );
    await tester.tap(find.byTooltip('Add clip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import video').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('holiday.mp4'), findsWidgets);
    expect(find.textContaining('Imported holiday.mp4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('import blocks clip when duration is unknown', (tester) async {
    await pumpEditor(
      tester,
      picker: FakePicker(MediaSource(path: '/tmp/mystery.mkv')),
      probe: FakeProbe(null),
    );
    await tester.tap(find.byTooltip('Add clip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import video').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Could not read the duration'), findsOneWidget);
    expect(find.textContaining('Clip not added'), findsOneWidget);
    // Timeline still has only the demo clips.
    // No timeline clip with that exact name (snackbar mentions it).
    expect(find.text('mystery.mkv'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelled pick changes nothing', (tester) async {
    await pumpEditor(tester, picker: FakePicker(null), probe: FakeProbe(10));
    await tester.tap(find.byTooltip('Add clip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import video').last);
    await tester.pump();
    expect(find.textContaining('Demo clip 1'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
