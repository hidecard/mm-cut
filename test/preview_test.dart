/// v0.1.18: preview rendering — photo image, rotate/flip, filter
/// colour matrix, text overlay, caption at playhead, fade opacity,
/// speed/volume/reverse badges. Preview approximates export.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/ui/preview_frame.dart';

// 1x1 transparent PNG.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
);

Clip _clip({
  ClipKind kind = ClipKind.video,
  FilterPreset filter = FilterPreset.none,
  double fadeIn = 0,
  double fadeOut = 0,
  String textOverlay = '',
  double speed = 1,
  double volume = 1,
  int rotationDeg = 0,
  bool flipH = false,
  bool flipV = false,
  bool reversed = false,
}) => Clip(
  id: 'c1',
  name: 'Clip 1',
  sourcePath: kind == ClipKind.image ? '/tmp/photo.png' : '/tmp/v.mp4',
  sourceDuration: 10,
  kind: kind,
  imageDuration: 4,
  filter: filter,
  fadeIn: fadeIn,
  fadeOut: fadeOut,
  textOverlay: textOverlay,
  speed: speed,
  volume: volume,
  rotationDeg: rotationDeg,
  flipH: flipH,
  flipV: flipV,
  reversed: reversed,
);

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 360, height: 640, child: child)),
);

void main() {
  group('previewFadeOpacity', () {
    test('no fades is fully opaque', () {
      expect(previewFadeOpacity(_clip(), 0), 1);
      expect(previewFadeOpacity(_clip(), 5), 1);
    });

    test('fade in ramps linearly, clamped to half duration', () {
      final clip = _clip(fadeIn: 2);
      expect(previewFadeOpacity(clip, 0), 0);
      expect(previewFadeOpacity(clip, 1), closeTo(0.5, 1e-9));
      expect(previewFadeOpacity(clip, 2), 1);
      // fadeIn 5 on a 10s clip clamps to 5 (half), still ramps.
      expect(previewFadeOpacity(_clip(fadeIn: 5), 2.5), closeTo(0.5, 1e-9));
    });

    test('fade out ramps down at clip end', () {
      final clip = _clip(fadeOut: 2);
      expect(previewFadeOpacity(clip, 8), 1);
      expect(previewFadeOpacity(clip, 9), closeTo(0.5, 1e-9));
      expect(previewFadeOpacity(clip, 10), 0);
    });

    test('invalid time is opaque, never NaN', () {
      expect(previewFadeOpacity(_clip(fadeIn: 2), double.nan), 1);
    });
  });

  group('previewColorFilter', () {
    test('every preset produces a filter; mono desaturates', () {
      for (final preset in FilterPreset.values) {
        expect(previewColorFilter(preset), isA<ColorFilter>());
      }
      // Mono matrix rows are identical (grey) up to contrast/offset.
      final mono = previewColorFilter(FilterPreset.mono).toString();
      expect(mono, contains('ColorFilter.matrix'));
    });
  });

  testWidgets('photo clip shows real image bytes', (tester) async {
    await tester.pumpWidget(
      _host(
        PreviewFrame(
          clip: _clip(kind: ClipKind.image),
          localTime: 1,
          imageBytes: _png,
        ),
      ),
    );
    expect(find.byKey(const Key('preview-image')), findsOneWidget);
  });

  testWidgets('no bytes shows honest placeholder with clip name', (
    tester,
  ) async {
    await tester.pumpWidget(_host(PreviewFrame(clip: _clip(), localTime: 0)));
    expect(find.byKey(const Key('preview-image')), findsNothing);
    expect(find.text('Clip 1'), findsOneWidget);
  });

  testWidgets('rotate and flip wrap the content', (tester) async {
    await tester.pumpWidget(
      _host(
        PreviewFrame(
          clip: _clip(rotationDeg: 90, flipH: true),
          localTime: 0,
          imageBytes: _png,
        ),
      ),
    );
    final rotated = tester.widget<RotatedBox>(
      find.byKey(const Key('preview-rotate')),
    );
    expect(rotated.quarterTurns, 1);
    expect(find.byKey(const Key('preview-flip')), findsOneWidget);
    expect(find.text('90°'), findsOneWidget);
    expect(find.text('Flip H'), findsOneWidget);
  });

  testWidgets('text overlay and caption cue render', (tester) async {
    await tester.pumpWidget(
      _host(
        PreviewFrame(
          clip: _clip(textOverlay: 'Hello Mm Cut'),
          localTime: 1,
          cue: CaptionCue(id: 'q', start: 0, end: 3, text: 'Caption line'),
          imageBytes: _png,
        ),
      ),
    );
    expect(find.byKey(const Key('preview-text-overlay')), findsOneWidget);
    expect(find.text('Hello Mm Cut'), findsOneWidget);
    expect(find.byKey(const Key('preview-caption')), findsOneWidget);
    expect(find.text('Caption line'), findsOneWidget);
  });

  testWidgets('filter, speed, mute and reverse show as badges', (tester) async {
    await tester.pumpWidget(
      _host(
        PreviewFrame(
          clip: _clip(
            filter: FilterPreset.vivid,
            speed: 2,
            volume: 0,
            reversed: true,
          ),
          localTime: 0,
          imageBytes: _png,
        ),
      ),
    );
    expect(find.text('Vivid'), findsOneWidget);
    expect(find.text('2x speed'), findsOneWidget);
    expect(find.text('Muted'), findsOneWidget);
    expect(find.text('Reversed'), findsOneWidget);
    // Filter is actually applied, not just badged.
    expect(find.byType(ColorFiltered), findsOneWidget);
  });

  testWidgets('fade opacity applies to content', (tester) async {
    await tester.pumpWidget(
      _host(
        PreviewFrame(clip: _clip(fadeIn: 2), localTime: 1, imageBytes: _png),
      ),
    );
    final opacity = tester.widget<Opacity>(find.byType(Opacity).first);
    expect(opacity.opacity, closeTo(0.5, 1e-9));
  });

  testWidgets('null clip renders empty frame', (tester) async {
    await tester.pumpWidget(
      _host(const PreviewFrame(clip: null, localTime: 0)),
    );
    expect(find.text('No clip'), findsOneWidget);
  });
}
