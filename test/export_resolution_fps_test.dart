import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';

void main() {
  group('ExportResolutionTier', () {
    test('tier labels mean the same short side in every aspect', () {
      final cases = <(AspectPreset, ExportResolutionTier, int, int)>[
        (AspectPreset.vertical, ExportResolutionTier.hd720, 720, 1280),
        (AspectPreset.vertical, ExportResolutionTier.fullHd, 1080, 1920),
        (AspectPreset.vertical, ExportResolutionTier.uhd4k, 2160, 3840),
        (AspectPreset.wide, ExportResolutionTier.hd720, 1280, 720),
        (AspectPreset.wide, ExportResolutionTier.fullHd, 1920, 1080),
        (AspectPreset.wide, ExportResolutionTier.uhd4k, 3840, 2160),
        (AspectPreset.square, ExportResolutionTier.hd720, 720, 720),
        (AspectPreset.square, ExportResolutionTier.fullHd, 1080, 1080),
        (AspectPreset.square, ExportResolutionTier.uhd4k, 2160, 2160),
      ];
      for (final (aspect, tier, width, height) in cases) {
        final settings = settingsFor(aspect, tier.heightFor(aspect));
        expect(settings.width, width, reason: '${aspect.label} ${tier.label}');
        expect(
          settings.height,
          height,
          reason: '${aspect.label} ${tier.label}',
        );
        expect(tier.sizeLabelFor(aspect), '$width×$height');
        expect(ExportResolutionTier.fromHeight(aspect, height), tier);
      }
    });

    test('legacy height-based values match no tier (no fake selection)', () {
      // Old chips stored raw heights: 1920 in 16:9 was 3412×1920.
      expect(ExportResolutionTier.fromHeight(AspectPreset.wide, 1920), isNull);
      expect(
        ExportResolutionTier.fromHeight(AspectPreset.vertical, 1080),
        isNull,
      );
      expect(
        ExportResolutionTier.fromHeight(AspectPreset.vertical, 720),
        isNull,
      );
    });
  });

  group('settingsFor fps + bitrate', () {
    test('default stays the proven 1080×1920@30, 8000 kbps', () {
      final s = settingsFor(AspectPreset.vertical, 1920);
      expect(s.fps, 30);
      expect(s.videoBitrateKbps, 8000);
      expect(s.watermark, isFalse);
    });

    test('fps picker values pass through; bitrate scales up only', () {
      final hd60 = settingsFor(AspectPreset.vertical, 1920, fps: 60);
      expect(hd60.fps, 60);
      expect(hd60.videoBitrateKbps, 16000);

      final film = settingsFor(AspectPreset.wide, 1080, fps: 24);
      expect(film.fps, 24);
      expect(film.videoBitrateKbps, 8000); // never below baseline

      final uhd30 = settingsFor(
        AspectPreset.wide,
        ExportResolutionTier.uhd4k.heightFor(AspectPreset.wide),
      );
      expect((uhd30.width, uhd30.height), (3840, 2160));
      expect(uhd30.videoBitrateKbps, 32000);

      final uhd60 = settingsFor(
        AspectPreset.vertical,
        ExportResolutionTier.uhd4k.heightFor(AspectPreset.vertical),
        fps: 60,
      );
      expect((uhd60.width, uhd60.height), (2160, 3840));
      expect(uhd60.videoBitrateKbps, 45000); // capped
    });
  });

  group('export plan carries fps + 4K dimensions', () {
    const core = LocalCoreService();
    final clips = [
      Clip(id: 'a', name: 'A', sourcePath: 'demo://a', sourceDuration: 10),
    ];

    test('4K60 plan: scale + fps filter + bitrate args', () {
      final settings = settingsFor(
        AspectPreset.wide,
        ExportResolutionTier.uhd4k.heightFor(AspectPreset.wide),
        fps: 60,
      );
      final plan = core.exportPlan(clips, settings, 'out.mp4').join(' ');
      expect(plan, contains('scale=3840:2160'));
      expect(plan, contains('fps=60'));
      expect(plan, contains('-b:v 45000k'));
      expect(plan, contains('libx264'));
    });

    test('24 fps plan', () {
      final settings = settingsFor(AspectPreset.vertical, 1920, fps: 24);
      final plan = core.exportPlan(clips, settings, 'out.mp4').join(' ');
      expect(plan, contains('scale=1080:1920'));
      expect(plan, contains('fps=24'));
    });
  });

  group('project file exportFps', () {
    test('round-trips 60; legacy files without the key default to 30', () {
      final project = MmCutProject(
        clips: const [],
        cues: const [],
        exportFps: 60,
      );
      expect(MmCutProject.decode(project.encode()).exportFps, 60);
      expect(project.copy().exportFps, 60);

      final legacy = project.toJson()..remove('exportFps');
      expect(MmCutProject.decode(jsonEncode(legacy)).exportFps, 30);

      final bogus = project.toJson()..['exportFps'] = 999;
      expect(MmCutProject.decode(jsonEncode(bogus)).exportFps, 30);
    });
  });
}
