import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/beat_detection.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/music_library.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/core/sidecar.dart';
import 'package:mm_cut/core/voice_recorder.dart';
import 'package:mm_cut/ui/editor_screen.dart';

Clip clip(String id, double dur) =>
    Clip(id: id, name: id, sourcePath: '/tmp/$id.mp4', sourceDuration: dur);

AudioTrack music() => AudioTrack(
  id: 'm1',
  name: 'music',
  sourcePath: '/tmp/music.mp3',
  volume: 0.5,
);
AudioTrack voice() => AudioTrack(
  id: 'v1',
  name: 'voice',
  sourcePath: '/tmp/voice.wav',
  kind: AudioTrackKind.voice,
  volume: 1,
  startOffset: 1,
  loop: false,
);

class FakeRecorder implements VoiceRecorder {
  bool recording = false;
  @override
  bool get isAvailable => true;
  @override
  String get statusLabel => 'fake recorder';
  @override
  bool get isRecording => recording;
  @override
  Future<void> start() async => recording = true;
  @override
  Future<VoiceRecording?> stop() async {
    recording = false;
    return const VoiceRecording(
      path: '/tmp/voiceover.wav',
      durationSeconds: 2.5,
    );
  }

  @override
  Future<void> cancel() async => recording = false;
}

class FakeBeatAnalyzer implements BeatAnalyzer {
  @override
  bool get isAvailable => true;
  @override
  String get statusLabel => 'fake beats';
  @override
  Future<List<double>> beatsFor(String sourcePath) async => [1.0, 2.0, 3.0];
}

void main() {
  const core = LocalCoreService();

  group('beat detection', () {
    test('clicks every 0.5s are found, silence yields none', () {
      const rate = 22050;
      final samples = Float64List(rate * 4);
      for (var beat = 0; beat < 8; beat++) {
        final start = (beat * 0.5 * rate).round();
        for (var i = 0; i < rate ~/ 20; i++) {
          samples[start + i] =
              0.9 *
              math.exp(-i / (rate * 0.01)) *
              math.sin(2 * math.pi * 120 * i / rate);
        }
      }
      final beats = detectBeats(samples, rate);
      expect(beats.length, inInclusiveRange(6, 9));
      expect(beats.first, lessThan(0.1));
      expect(detectBeats(Float64List(rate * 2), rate), isEmpty);
    });

    test('bundled upbeat loop yields a plausible beat grid', () {
      final loop = bundledLoopById('upbeat-pluck')!;
      final beats = detectBeats(renderLoopSamples(loop), musicSampleRate);
      // 120 BPM, 8s loop: strong onsets at least every beat.
      expect(beats.length, greaterThanOrEqualTo(6));
    });

    test('WAV PCM16 round-trips through the parser', () {
      final loop = bundledLoopById('deep-pulse')!;
      final parsed = parseWavPcm16(renderLoopWav(loop));
      expect(parsed, isNotNull);
      expect(parsed!.sampleRate, musicSampleRate);
      expect(detectBeats(parsed.samples, parsed.sampleRate), isNotEmpty);
      expect(parseWavPcm16(Uint8List(10)), isNull);
    });

    test('timeline beats repeat with loop, nearest snaps', () {
      final beats = timelineBeats(
        markers: const [0.5, 1.5],
        offset: 1,
        loop: true,
        loopDuration: 4,
        totalDuration: 11,
      );
      expect(beats, [1.5, 2.5, 5.5, 6.5, 9.5, 10.5]);
      expect(nearestBeat(beats, 6.1), 6.5);
      expect(nearestBeat(const [], 1), isNull);
    });
  });

  group('auto-duck export graph', () {
    test('voice track sidechains music', () {
      final plan = core.exportPlan(
        [clip('a', 10)],
        ExportSettings(audioTracks: [music(), voice()]),
        '/tmp/out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains('asplit=2[voicekey][voicemix]'));
      expect(joined, contains('sidechaincompress=threshold=0.02'));
      expect(joined, contains('[musicduck]'));
      expect(joined, contains('amix=inputs=3'));
    });

    test('caption ranges envelope music without voice track', () {
      final plan = core.exportPlan(
        [clip('a', 10)],
        ExportSettings(
          audioTracks: [music()],
          duckRanges: const [DuckRange(1, 3), DuckRange(5, 6)],
        ),
        '/tmp/out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, contains("volume='if(between(t\\,1.000\\,3.000)"));
      expect(joined, contains('eval=frame'));
      expect(joined, isNot(contains('sidechaincompress')));
    });

    test('duck off keeps plain amix', () {
      final plan = core.exportPlan(
        [clip('a', 10)],
        ExportSettings(
          audioTracks: [music(), voice()],
          duckMusic: false,
          duckRanges: const [DuckRange(1, 3)],
        ),
        '/tmp/out.mp4',
      );
      final joined = plan.join(' ');
      expect(joined, isNot(contains('sidechaincompress')));
      expect(joined, contains('amix=inputs=3'));
    });
  });

  test('project round-trips duckMusic + beat markers', () {
    final project = MmCutProject(
      clips: [clip('a', 5)],
      cues: const [],
      duckMusic: false,
      audioTracks: [
        music()..beatMarkers = [0.5, 1.0],
      ],
    );
    final back = MmCutProject.decode(project.encode());
    expect(back.duckMusic, isFalse);
    expect(back.audioTracks.single.beatMarkers, [0.5, 1.0]);
    // Old projects without the fields default sensibly.
    final old = MmCutProject.decode(
      '{"app":"mm-cut","version":1,"clips":[],"cues":[]}',
    );
    expect(old.duckMusic, isTrue);
  });

  testWidgets('voiceover record adds track; beats detect + snap split', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = MmCutProject(
      clips: [
        Clip(
          id: 'c1',
          name: 'Main',
          sourcePath: 'demo://main',
          sourceDuration: 12,
        ),
      ],
      cues: const [],
      audioTracks: [
        AudioTrack(
          id: 'm1',
          name: 'Upbeat Pluck',
          sourcePath: '/tmp/loop.wav',
          sourceDuration: 8,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          initialProject: project,
          voiceRecorder: FakeRecorder(),
          beatAnalyzer: FakeBeatAnalyzer(),
          thumbnailProvider: const UnavailableThumbnailProvider(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Scroll the edit panel to the audio section.
    await tester.scrollUntilVisible(
      find.byKey(const Key('voiceover-record')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await Scrollable.ensureVisible(tester.element(find.byKey(const Key('voiceover-record'))), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voiceover-record')));
    await tester.pump();
    expect(find.textContaining('Stop ·'), findsOneWidget);
    await tester.tap(find.byKey(const Key('voiceover-record')));
    // No pumpAndSettle while the record timer may still tick.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Voiceover added at'), findsOneWidget);
    expect(find.textContaining('Voice: Voiceover'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('detect-beats-m1')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await Scrollable.ensureVisible(tester.element(find.byKey(const Key('detect-beats-m1'))), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detect-beats-m1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 beat markers'), findsWidgets);
    expect(find.text('Beats'), findsOneWidget);

    await Scrollable.ensureVisible(tester.element(find.byKey(const Key('snap-beat-m1'))), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('snap-beat-m1')));
    await tester.pumpAndSettle();
    // Playhead snapped to 1.0s and the clip split there.
    expect(find.textContaining('0:01.0 /'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
