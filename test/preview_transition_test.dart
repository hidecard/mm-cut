/// v0.3.1: blended transition preview — blend math against the
/// export xfade overlap window, plus editor wiring (both clips
/// rendered with incoming opacity mid-overlap, single clip
/// outside it). Real decode is device proof.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/core/sidecar.dart';
import 'package:mm_cut/ui/editor_screen.dart';
import 'package:mm_cut/ui/preview_player.dart';
import 'package:mm_cut/ui/preview_transition.dart';

Clip _clip(
  String id, {
  double seconds = 4,
  TransitionType transition = TransitionType.none,
  double transitionSeconds = 0.5,
}) => Clip(
  id: id,
  name: id,
  sourcePath: '/tmp/$id.mp4',
  sourceDuration: seconds,
  trimStart: 0,
  trimEnd: seconds,
  transitionIn: transition,
  transitionDuration: transitionSeconds,
);

PreviewTransitionBlend? _blend(List<Clip> clips, double playhead) {
  const core = LocalCoreService();
  return previewTransitionBlend(
    clips: clips,
    starts: core.clipStartTimes(clips),
    transitionDurations: core.transitionDurations(clips),
    playhead: playhead,
  );
}

class _FakePlayer implements PreviewPlayerController {
  String? _path;

  @override
  bool get isReady => _path != null;
  @override
  String? get openedPath => _path;
  @override
  Duration get position => Duration.zero;
  @override
  Future<void> open(String path) async => _path = path;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(Duration position) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> dispose() async {}
  @override
  Widget buildView(BuildContext context, {required bool crop}) =>
      const SizedBox.expand();
}

void main() {
  group('preview transition blend math', () {
    test('fade: opacity ramps across the export overlap window', () {
      // 4s + 4s with 2s overlap: starts [0, 2], window [2, 4).
      final clips = [
        _clip('a'),
        _clip('b', transition: TransitionType.fade, transitionSeconds: 2),
      ];
      expect(_blend(clips, 1.9), isNull);
      final start = _blend(clips, 2)!;
      expect(start.outgoingIndex, 0);
      expect(start.incomingIndex, 1);
      expect(start.progress, 0);
      expect(start.incomingOpacity, 0);
      expect(_blend(clips, 3)!.incomingOpacity, closeTo(0.5, 1e-9));
      expect(_blend(clips, 3.5)!.incomingOpacity, closeTo(0.75, 1e-9));
      expect(_blend(clips, 4), isNull);
      expect(_blend(clips, 7.9), isNull);
    });

    test('dissolve approximates with the same opacity ramp', () {
      final clips = [
        _clip('a'),
        _clip('b', transition: TransitionType.dissolve, transitionSeconds: 1),
      ];
      // Window [3, 4).
      final blend = _blend(clips, 3.25)!;
      expect(blend.type, TransitionType.dissolve);
      expect(blend.incomingOpacity, closeTo(0.25, 1e-9));
      expect(blend.incomingOffsetX, 0);
      expect(blend.outgoingOffsetX, 0);
    });

    test('slide: full opacity, incoming from right, outgoing left', () {
      final clips = [
        _clip('a'),
        _clip('b', transition: TransitionType.slide, transitionSeconds: 2),
      ];
      final blend = _blend(clips, 2.5)!;
      expect(blend.progress, closeTo(0.25, 1e-9));
      expect(blend.incomingOpacity, 1);
      expect(blend.incomingOffsetX, closeTo(0.75, 1e-9));
      expect(blend.outgoingOffsetX, closeTo(-0.25, 1e-9));
    });

    test('none / first clip / clamped tiny overlap never blend', () {
      expect(_blend([_clip('a'), _clip('b')], 3.9), isNull);
      expect(
        _blend([_clip('a', transition: TransitionType.fade)], 0.1),
        isNull,
      );
      // 0.01s request clamps below one frame -> plain cut in
      // export, so no blend in preview either.
      final clips = [
        _clip('a'),
        _clip('b', transition: TransitionType.fade, transitionSeconds: 0.01),
      ];
      expect(_blend(clips, 3.99), isNull);
      expect(_blend(clips, double.nan), isNull);
    });

    test('second transition blends its own pair', () {
      final clips = [
        _clip('a'),
        _clip('b', transition: TransitionType.fade, transitionSeconds: 1),
        _clip('c', transition: TransitionType.slide, transitionSeconds: 1),
      ];
      // starts [0, 3, 6]; windows [3,4) and [6,7).
      expect(_blend(clips, 3.5)!.incomingIndex, 1);
      final second = _blend(clips, 6.5)!;
      expect(second.outgoingIndex, 1);
      expect(second.incomingIndex, 2);
      expect(second.type, TransitionType.slide);
    });
  });

  testWidgets('editor blends both clips mid-overlap only', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = MmCutProject(
      clips: [
        _clip('a'),
        _clip('b', transition: TransitionType.fade, transitionSeconds: 2),
      ],
      cues: const [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          initialProject: project,
          thumbnailProvider: const UnavailableThumbnailProvider(),
          previewPlayerFactory: _FakePlayer.new,
        ),
      ),
    );
    await tester.pump();
    // Playhead 0: single clip, no blend layers.
    expect(find.byKey(const Key('preview-transition-incoming')), findsNothing);
    await tester.tap(find.text('Play'));
    await tester.pump();
    // 30 ticks of 0.1s -> playhead 3.0, mid-overlap [2, 4).
    await tester.pump(const Duration(seconds: 3));
    expect(
      find.byKey(const Key('preview-transition-outgoing')),
      findsOneWidget,
    );
    final incoming = tester.widget<Opacity>(
      find.byKey(const Key('preview-transition-incoming')),
    );
    expect(incoming.opacity, closeTo(0.5, 0.11));
    // Past the overlap (playhead 5) the blend layers are gone.
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(const Key('preview-transition-incoming')), findsNothing);
    await tester.tap(find.text('Pause'));
    await tester.pump();
  });
}
