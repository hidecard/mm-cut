/// v0.3.0: multi-track preview audio — sync/duck math and editor
/// wiring with fake players (real decode is device proof).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/ui/editor_screen.dart';
import 'package:mm_cut/ui/preview_audio.dart';
import 'package:mm_cut/ui/preview_player.dart';

AudioTrack _music({double offset = 0, bool loop = true, double? dur = 10}) =>
    AudioTrack(
      id: 'm1',
      name: 'Music',
      sourcePath: '/tmp/music.mp3',
      volume: 0.8,
      startOffset: offset,
      loop: loop,
      sourceDuration: dur,
    );

AudioTrack _voice({double offset = 2, double? dur = 3}) => AudioTrack(
  id: 'v1',
  name: 'Voice',
  sourcePath: '/tmp/voice.wav',
  kind: AudioTrackKind.voice,
  volume: 1,
  startOffset: offset,
  loop: false,
  sourceDuration: dur,
);

class _FakePlayer implements PreviewPlayerController {
  String? _path;
  Duration _position = Duration.zero;
  final List<String> calls = [];

  @override
  bool get isReady => _path != null;
  @override
  String? get openedPath => _path;
  @override
  Duration get position => _position;
  @override
  Future<void> open(String path) async {
    _path = path;
    calls.add('open:$path');
  }

  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> seekTo(Duration p) async {
    _position = p;
    calls.add('seek:${p.inMilliseconds}');
  }

  @override
  Future<void> setSpeed(double s) async => calls.add('speed:$s');
  @override
  Future<void> setVolume(double v) async => calls.add('volume:$v');
  @override
  Future<void> dispose() async => calls.add('dispose');
  @override
  Widget buildView(BuildContext context, {required bool crop}) =>
      const SizedBox.expand();
}

void main() {
  group('preview audio sync math', () {
    test('active window honours offset, duration and loop', () {
      expect(previewTrackActive(_voice(), 1.9), isFalse);
      expect(previewTrackActive(_voice(), 2), isTrue);
      expect(previewTrackActive(_voice(), 4.9), isTrue);
      expect(previewTrackActive(_voice(), 5), isFalse);
      expect(previewTrackActive(_music(), 999), isTrue); // loops
      expect(previewTrackActive(_music(loop: false), 10), isFalse);
      expect(previewTrackActive(_music(dur: null, loop: false), 999), isTrue);
    });

    test('source time wraps looping tracks, clamps others', () {
      expect(previewTrackSourceTime(_music(), 25), 5);
      expect(previewTrackSourceTime(_voice(), 3.5), 1.5);
      expect(previewTrackSourceTime(_voice(), 99), 3);
      expect(previewTrackSourceTime(_voice(), 0), 0);
    });

    test('ducking: voice active or caption cue, only when enabled', () {
      final tracks = [_music(), _voice()];
      expect(
        previewMusicDucked(
          tracks: tracks,
          duckMusic: true,
          duckRanges: const [],
          playhead: 3,
        ),
        isTrue,
      );
      expect(
        previewMusicDucked(
          tracks: tracks,
          duckMusic: true,
          duckRanges: const [],
          playhead: 1,
        ),
        isFalse,
      );
      expect(
        previewMusicDucked(
          tracks: [_music()],
          duckMusic: true,
          duckRanges: const [DuckRange(0, 2)],
          playhead: 1,
        ),
        isTrue,
      );
      expect(
        previewMusicDucked(
          tracks: tracks,
          duckMusic: false,
          duckRanges: const [DuckRange(0, 9)],
          playhead: 3,
        ),
        isFalse,
      );
    });

    test('volume: ducked music at 25%, voice untouched, inactive 0', () {
      expect(
        previewTrackVolume(_music(), ducked: true, playhead: 3),
        closeTo(0.2, 1e-9),
      );
      expect(previewTrackVolume(_music(), ducked: false, playhead: 3), 0.8);
      expect(previewTrackVolume(_voice(), ducked: true, playhead: 3), 1);
      expect(previewTrackVolume(_voice(), ducked: true, playhead: 0), 0);
    });
  });

  testWidgets('editor plays music+voice in preview, ducked', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final players = <_FakePlayer>[];
    final project = MmCutProject(
      clips: [
        Clip(
          id: 'c1',
          name: 'Clip',
          sourcePath: '/tmp/v.mp4',
          sourceDuration: 20,
          trimStart: 0,
          trimEnd: 10,
        ),
      ],
      cues: const [],
      audioTracks: [_music(), _voice(offset: 0)],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          initialProject: project,
          previewPlayerFactory: () {
            final p = _FakePlayer();
            players.add(p);
            return p;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final byPath = {for (final p in players) p.openedPath: p};
    expect(byPath.keys, containsAll(['/tmp/music.mp3', '/tmp/voice.wav']));
    expect(byPath['/tmp/music.mp3']!.calls, contains('play'));
    expect(byPath['/tmp/voice.wav']!.calls, contains('play'));
    // Voice active at playhead 0 => music ducked to 0.8 * 0.25.
    expect(byPath['/tmp/music.mp3']!.calls, contains('volume:0.2'));
    expect(byPath['/tmp/voice.wav']!.calls, contains('volume:1.0'));
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(byPath['/tmp/music.mp3']!.calls, contains('pause'));
  });
}
