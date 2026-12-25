import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_templates.dart';
import 'package:mm_cut/ui/preview_frame.dart';
import 'package:mm_cut/ui/preview_transition.dart';

void main() {
  test('v0.5 effects catalogue counts + groups', () {
    expect(FilterPreset.values.length, 12);
    expect(TransitionType.values.length, 9);
    expect(AnimationPreset.values.length, 6);
    expect(CaptionStylePreset.values.length, 8);
    expect(textTemplates.length, 13);
    expect(stickerPresets.length, 16);
    expect(projectTemplates.length, 12);
    for (final g in ['Basic', 'Warm', 'Cool', 'Drama']) {
      expect(FilterPreset.values.any((f) => f.group == g), isTrue);
    }
    for (final t in projectTemplates) {
      expect(t.musicLoop, isNotNull, reason: t.id);
    }
  });

  test('new filters/transitions/animations reach export plan', () {
    const core = LocalCoreService();
    for (final f in FilterPreset.values) {
      final plan = core.exportPlan(
        [
          Clip(
            id: 'a',
            name: 'a.mp4',
            sourcePath: '/tmp/a.mp4',
            sourceDuration: 4,
            filter: f,
          ),
          Clip(
            id: 'b',
            name: 'b.mp4',
            sourcePath: '/tmp/b.mp4',
            sourceDuration: 4,
            transitionIn: TransitionType.circle,
            transitionDuration: 0.5,
            animation: AnimationPreset.panRight,
          ),
        ],
        const ExportSettings(width: 720, height: 1280),
        '/tmp/out.mp4',
      );
      final args = plan.join(' ');
      if (f == FilterPreset.sunset)
        expect(args, contains('colorbalance=rs=0.20'));
      if (f == FilterPreset.noir) expect(args, contains('vignette'));
      expect(args, contains('xfade=transition=circleopen'));
      expect(args, contains('zoompan'));
    }
  });

  test('preview approximations for new effects', () {
    for (final f in FilterPreset.values) {
      expect(previewColorFilter(f), isNotNull);
    }
    final clip = Clip(
      id: 'a',
      name: 'a.mp4',
      sourcePath: '/tmp/a.mp4',
      sourceDuration: 4,
      animation: AnimationPreset.pulse,
    );
    expect(previewZoomScale(clip, 1), closeTo(1.15, 0.11));
    final blend = previewTransitionBlend(
      clips: [
        Clip(
          id: 'a',
          name: 'a.mp4',
          sourcePath: '/tmp/a.mp4',
          sourceDuration: 4,
        ),
        Clip(
          id: 'b',
          name: 'b.mp4',
          sourcePath: '/tmp/b.mp4',
          sourceDuration: 4,
          transitionIn: TransitionType.wipe,
          transitionDuration: 1,
        ),
      ],
      starts: const [0, 3],
      transitionDurations: const [0, 1],
      playhead: 3.5,
    );
    expect(blend!.incomingOffsetX, closeTo(0.5, 0.001));
  });
}
