import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/models.dart';

Clip _clip() => Clip(
      id: 'c1',
      sourcePath: '/tmp/in.mp4',
      name: 'in.mp4',
      sourceDuration: 10,
    );

void main() {
  group('v0.7 export resolution / fps API', () {
    test('fps choices and clamp', () {
      expect(exportFpsChoices, [24, 30, 60]);
      expect(cleanExportFps(0), 1);
      expect(cleanExportFps(24), 24);
      expect(cleanExportFps(60), 60);
      expect(cleanExportFps(999), 120);
    });

    test('4K and 60fps settings', () {
      final uhd60 = settingsFor(AspectPreset.wide, 2160, fps: 60);
      expect(uhd60.width, 3840);
      expect(uhd60.height, 2160);
      expect(uhd60.fps, 60);
      final uhd30 = settingsFor(AspectPreset.wide, 2160, fps: 30);
      expect(uhd30.fps, 30);
      expect(uhd30.videoBitrateKbps, 40000);
      expect(uhd60.videoBitrateKbps, greaterThan(uhd30.videoBitrateKbps));
      final hd60 = settingsFor(AspectPreset.wide, 1080, fps: 60);
      expect(hd60.width, 1920);
      expect(hd60.height, 1080);
      expect(hd60.fps, 60);
    });

    test('vertical height is the literal height', () {
      final vertical = settingsFor(AspectPreset.vertical, 2160, fps: 60);
      expect(vertical.height, 2160);
      expect(vertical.width, 1214);
      expect(vertical.fps, 60);
    });

    test('fps reaches the export args', () {
      final args = const LocalCoreService().exportPlan(
        [_clip()],
        settingsFor(AspectPreset.wide, 2160, fps: 60),
        'out.mp4',
      );
      expect(args, containsAllInOrder(['-r', '60']));
      expect(args.join(' '), contains('scale=3840:2160'));
    });
  });
}
