/// v0.1.22: decoded preview playback — sync math, blockers, and
/// editor wiring with a fake player controller (no platform
/// decoder in tests; real decode is Android/iOS/macOS only).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/media_import.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/ui/editor_screen.dart';
import 'package:mm_cut/ui/preview_frame.dart';
import 'package:mm_cut/ui/preview_player.dart';

Clip _clip({
  String path = '/tmp/v.mp4',
  ClipKind kind = ClipKind.video,
  double trimStart = 2,
  double trimEnd = 10,
  double speed = 2,
  double volume = 1.5,
  bool reversed = false,
  bool freezeFrame = false,
}) => Clip(
  id: 'c1',
  name: 'Clip 1',
  sourcePath: path,
  sourceDuration: 20,
  trimStart: trimStart,
  trimEnd: trimEnd,
  speed: speed,
  volume: volume,
  kind: kind,
  reversed: reversed,
  freezeFrame: freezeFrame,
);

class FakePreviewPlayer implements PreviewPlayerController {
  FakePreviewPlayer({this.failOpen = false});
  final bool failOpen;
  String? _openedPath;
  Duration _position = Duration.zero;
  final List<String> calls = [];

  @override
  bool get isReady => _openedPath != null;
  @override
  String? get openedPath => _openedPath;
  @override
  Duration get position => _position;

  @override
  Future<void> open(String path) async {
    calls.add('open:$path');
    if (failOpen) throw UnsupportedError('no decoder here');
    _openedPath = path;
    _position = Duration.zero;
  }

  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> seekTo(Duration position) async {
    _position = position;
    calls.add('seek:${position.inMilliseconds}');
  }

  @override
  Future<void> setSpeed(double speed) async => calls.add('speed:$speed');
  @override
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');
  @override
  Future<void> dispose() async => calls.add('dispose');

  @override
  Widget buildView(BuildContext context, {required bool crop}) =>
      const SizedBox.expand(key: Key('fake-video-surface'));
}

class _Picker extends MediaPicker {
  @override
  Future<MediaSource?> pickVideo() async =>
      MediaSource(path: '/tmp/holiday.mp4');
}

class _Probe extends MediaProbe {
  @override
  Future<double?> probeDurationSeconds(MediaSource source) async => 42;
}

Future<void> _pumpEditor(WidgetTester tester, FakePreviewPlayer player) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: EditorScreen(
        mediaPicker: _Picker(),
        mediaProbe: _Probe(),
        previewPlayerFactory: () => player,
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.byTooltip('Add clip'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Import video').last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  group('preview playback sync math', () {
    test('source time honours trim start and speed, clamped', () {
      final clip = _clip(); // trim 2-10 @2x => 4s timeline
      expect(clip.duration, 4);
      expect(previewSourceTime(clip, 0), 2);
      expect(previewSourceTime(clip, 1), 4);
      expect(previewSourceTime(clip, 4), 10);
      expect(previewSourceTime(clip, 99), 10);
      expect(previewSourceTime(clip, -1), 2);
      expect(previewSourceTime(clip, double.nan), 2);
    });

    test('player volume caps export gain at 1.0', () {
      expect(previewPlayerVolume(_clip(volume: 1.5)), 1);
      expect(previewPlayerVolume(_clip(volume: 0.5)), 0.5);
      expect(previewPlayerVolume(_clip(volume: 0)), 0);
    });

    test('seek only on real drift; scrub is tighter than playing', () {
      expect(
        previewNeedsSeek(expectedSeconds: 5, actualSeconds: 5.2, playing: true),
        isFalse,
      );
      expect(
        previewNeedsSeek(expectedSeconds: 5, actualSeconds: 4.4, playing: true),
        isTrue,
      );
      expect(
        previewNeedsSeek(
          expectedSeconds: 5,
          actualSeconds: 5.2,
          playing: false,
        ),
        isTrue,
      );
      expect(
        previewNeedsSeek(
          expectedSeconds: double.nan,
          actualSeconds: 0,
          playing: false,
        ),
        isFalse,
      );
    });

    test('decoder routing: Win/Linux media_kit, else video_player', () {
      expect(
        previewPlayerKind(isWindows: true, isLinux: false),
        PreviewPlayerKind.mediaKit,
      );
      expect(
        previewPlayerKind(isWindows: false, isLinux: true),
        PreviewPlayerKind.mediaKit,
      );
      expect(
        previewPlayerKind(isWindows: false, isLinux: false),
        PreviewPlayerKind.videoPlayer,
      );
    });

    test('blockers: demo/photo/freeze/reverse fall back honestly', () {
      expect(previewPlaybackBlocker(_clip()), isNull);
      expect(previewPlaybackBlocker(_clip(path: 'demo://x')), isNotNull);
      expect(
        previewPlaybackBlocker(_clip(kind: ClipKind.image)),
        contains('photo'),
      );
      expect(
        previewPlaybackBlocker(_clip(freezeFrame: true)),
        contains('freeze'),
      );
      expect(
        previewPlaybackBlocker(_clip(reversed: true)),
        contains('reversed'),
      );
    });
  });

  testWidgets('PreviewFrame shows decoded surface over thumbnail', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreviewFrame(
            clip: _clip(),
            localTime: 0,
            videoView: const SizedBox(key: Key('surface')),
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('preview-video')), findsOneWidget);
    expect(find.byKey(const Key('surface')), findsOneWidget);
    expect(find.byKey(const Key('preview-image')), findsNothing);
  });

  testWidgets('playback opens real clip at playhead, applies play', (
    tester,
  ) async {
    final player = FakePreviewPlayer();
    await _pumpEditor(tester, player);
    // Demo clips first (12+20+8=40s): thumbnail status, no open yet.
    expect(find.textContaining('demo clip'), findsWidgets);
    expect(player.calls.where((c) => c.startsWith('open')), isEmpty);

    await tester.tap(find.text('Play'));
    await tester.pump();
    // Advance past the demo clips into the imported clip.
    await tester.pump(const Duration(seconds: 41));
    await tester.pump();
    expect(player.calls, contains('open:/tmp/holiday.mp4'));
    expect(player.calls, contains('play'));
    expect(player.calls, contains('speed:1.0'));
    expect(player.calls, contains('volume:1.0'));
    expect(find.byKey(const Key('fake-video-surface')), findsOneWidget);
    expect(find.textContaining('Decoded playback'), findsOneWidget);

    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(player.calls.last, 'pause');
    expect(tester.takeException(), isNull);
  });

  testWidgets('decoder failure falls back to thumbnail with reason', (
    tester,
  ) async {
    final player = FakePreviewPlayer(failOpen: true);
    await _pumpEditor(tester, player);
    await tester.tap(find.text('Play'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 41));
    await tester.pump();
    expect(player.calls, contains('open:/tmp/holiday.mp4'));
    expect(find.byKey(const Key('fake-video-surface')), findsNothing);
    expect(find.textContaining('decoded playback unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
