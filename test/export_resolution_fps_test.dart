import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';

void main() {
  group('v0.7 export resolution / fps API', () {
    test('fps choices and clamp', () {
      expect(exportFpsChoices, [24, 30, 60]);
      expect(cleanExportFps(0), 1);
      expect(cleanExportFps(24), 24);
      expect(cleanExportFps(60), 60);
      expect(cleanExportFps(999), 120);
    });

    test('short-side heights mean the same in every aspect', () {
      final cases = <(AspectPreset, int, int, int)>[
        (AspectPreset.vertical, 720, 720, 1280),
        (AspectPreset.vertical, 1080, 1080, 1920),
        (AspectPreset.vertical, 2160, 2160, 3840),
        (AspectPreset.wide, 720, 1280, 720),
        (AspectPreset.wide, 1080, 1920, 1080),
        (AspectPreset.wide, 2160, 3840, 2160),
        (AspectPreset.square, 720, 720, 720),
        (AspectPreset.square, 1080, 1080, 1080),
        (AspectPreset.square, 2160, 2160, 2160),
      ];
      for (final (aspect, shortSide, width, height) in cases) {
        final settings = settingsFor(aspect, shortSide);
        expect(settings.width, width, reason: '${aspect.label} $shortSide');
        expect(settings.height, height, reason: '${aspect.label} $shortSide');
      }
    });
  });

  group('export fps plumbing', () {
    test('old projects default to 30 fps', () {
      final project = ProjectFile.decode(
        jsonEncode({'version': 1, 'name': 'old', 'clips': []}),
      );
      expect(project.exportFps, 30);
    });

    test('exportFps round-trips through project JSON', () {
      final project = Project.empty(name: 'x')..exportFps = 60;
      final decoded = ProjectFile.decode(ProjectFile.encode(project));
      expect(decoded.exportFps, 60);
    });

    test('fps reaches the export plan and caps the bitrate', () {
      final plan = const DartCoreService().exportPlan(
        Project.empty(name: 'x')..exportFps = 60,
        aspect: AspectPreset.wide,
        height: 2160,
      );
      expect(plan.fps, 60);
      expect(plan.width, 3840);
      expect(plan.height, 2160);
      expect(plan.videoBitrateKbps, 45000);
    });

    test('4K30 keeps its existing bitrate', () {
      final plan = const DartCoreService().exportPlan(
        Project.empty(name: 'x'),
        aspect: AspectPreset.wide,
        height: 2160,
      );
      expect(plan.fps, 30);
      expect(plan.videoBitrateKbps, 32000);
    });

    test('executor emits -r only when fps is set', () {
      ExportPlan plan(int? fps) => ExportPlan(
            width: 1080,
            height: 1920,
            videoBitrateKbps: 10000,
            fps: fps,
          );
      expect(ExportExecutor.exportArgs(plan(60), 'in.mp4', 'out.mp4'),
          containsAllInOrder(['-r', '60']));
      expect(ExportExecutor.exportArgs(plan(null), 'in.mp4', 'out.mp4'),
          isNot(contains('-r')));
    });
  });

  group('vertical 4K export guard', () {
    test('vertical 2160-wide plan is really 2160x3840', () {
      final plan = const DartCoreService().exportPlan(
        Project.empty(name: 'x')..exportFps = 60,
        aspect: AspectPreset.vertical,
        height: 3840,
      );
      expect(plan.width, 2160);
      expect(plan.height, 3840);
      expect(plan.fps, 60);
    });
  });
}
