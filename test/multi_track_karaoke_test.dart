import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/auto_caption.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';

Clip clip(String id, double dur) =>
    Clip(id: id, name: id, sourcePath: '/tmp/$id.mp4', sourceDuration: dur);

void main() {
  const core = LocalCoreService();

  test('multi-track export: amix inputs, adelay, loop only when set', () {
    final plan = core.exportPlan(
      [clip('a', 10)],
      ExportSettings(
        audioTracks: [
          AudioTrack(
            id: 'm1',
            name: 'music',
            sourcePath: '/tmp/music.mp3',
            volume: 0.4,
          ),
          AudioTrack(
            id: 'v1',
            name: 'voice',
            sourcePath: '/tmp/voice.wav',
            kind: AudioTrackKind.voice,
            volume: 1,
            startOffset: 2.5,
            loop: false,
          ),
          AudioTrack(
            id: 'late',
            name: 'late',
            sourcePath: '/tmp/late.mp3',
            startOffset: 99,
          ),
        ],
      ),
      '/tmp/out.mp4',
    );
    final joined = plan.join(' ');
    expect(joined, contains('-stream_loop -1 -i /tmp/music.mp3'));
    expect(joined, contains('-i /tmp/voice.wav'));
    expect(joined, isNot(contains('late.mp3')));
    expect(joined, contains('adelay=2500|2500'));
    expect(joined, contains('amix=inputs=3'));
    expect(joined, contains('volume=0.400'));
    expect(joined, contains('atrim=0:7.500'));
  });

  test('legacy background track still mixes as one track', () {
    final plan = core.exportPlan(
      [clip('a', 5)],
      const ExportSettings(
        backgroundTrack: BackgroundTrack(
          name: 'bg',
          sourcePath: '/tmp/bg.mp3',
          volume: 0.5,
        ),
      ),
      '/tmp/out.mp4',
    );
    expect(plan.join(' '), contains('amix=inputs=2'));
  });

  test('whisper -ojf tokens group into words with timing', () {
    final json = jsonEncode({
      'transcription': [
        {
          'offsets': {'from': 0, 'to': 2000},
          'text': ' Hello world!',
          'tokens': [
            {
              'text': '[_BEG_]',
              'offsets': {'from': 0, 'to': 0},
            },
            {
              'text': ' Hel',
              'offsets': {'from': 100, 'to': 400},
            },
            {
              'text': 'lo',
              'offsets': {'from': 400, 'to': 700},
            },
            {
              'text': ' world',
              'offsets': {'from': 900, 'to': 1500},
            },
            {
              'text': '!',
              'offsets': {'from': 1500, 'to': 1600},
            },
          ],
        },
        {
          'offsets': {'from': 2000, 'to': 3000},
          'text': ' No tokens here',
        },
      ],
    });
    final cues = parseWhisperJson(json);
    expect(cues, hasLength(2));
    expect(cues[0].words.map((w) => w.text), ['Hello', 'world!']);
    expect(cues[0].words[0].start, 0.1);
    expect(cues[0].words[1].end, 1.6);
    expect(cues[1].words, isEmpty);
    expect(
      whisperArgs(
        modelPath: 'm',
        wavPath: 'w',
        outputBasePath: 'o',
        language: CaptionLanguage.auto,
      ),
      contains('-ojf'),
    );
  });

  test('karaoke ASS has \\k timings; plain cue stays plain', () {
    final ass = core.captionsToAss([
      CaptionCue(
        id: 'c1',
        start: 0,
        end: 2,
        text: 'Hello world!',
        words: [
          CaptionWord(text: 'Hello', start: 0.1, end: 0.7),
          CaptionWord(text: 'world!', start: 0.9, end: 1.6),
        ],
      ),
      CaptionCue(id: 'c2', start: 3, end: 4, text: 'Plain {line}'),
    ], CaptionStylePreset.karaoke);
    expect(ass, contains('[V4+ Styles]'));
    expect(ass, contains(r'{\k10}{\k60}Hello'));
    expect(ass, contains(r'{\k20}{\k70}world!'));
    expect(ass, contains('Plain (line)'));
    expect(ass, contains('Dialogue: 0,0:00:00.00,0:00:02.00'));
  });

  test('project round-trips audio tracks + cue words; undo restores', () {
    final project = MmCutProject(
      clips: [clip('a', 10)],
      cues: [
        CaptionCue(
          id: 'c1',
          start: 0,
          end: 2,
          text: 'Hi there',
          words: [CaptionWord(text: 'Hi', start: 0, end: 0.5)],
        ),
      ],
      audioTracks: [
        AudioTrack(
          id: 'v1',
          name: 'voice',
          sourcePath: '/tmp/voice.wav',
          kind: AudioTrackKind.voice,
          volume: 1.2,
          startOffset: 3,
          loop: false,
        ),
      ],
    );
    final decoded = MmCutProject.decode(project.encode());
    expect(decoded.audioTracks, hasLength(1));
    expect(decoded.audioTracks.single.kind, AudioTrackKind.voice);
    expect(decoded.audioTracks.single.startOffset, 3);
    expect(decoded.audioTracks.single.loop, isFalse);
    expect(decoded.cues.single.words.single.text, 'Hi');

    final history = ProjectHistory()
      ..record(MmCutProject(clips: [clip('a', 10)], cues: []))
      ..record(project);
    expect(history.undo()!.audioTracks, isEmpty);
    expect(history.redo()!.audioTracks, hasLength(1));
  });

  test('FFmpeg smoke: multi-track amix/adelay + karaoke ASS burn-in', () async {
    final which = await Process.run('which', ['ffmpeg']);
    if (which.exitCode != 0) {
      markTestSkipped('ffmpeg not installed');
      return;
    }
    final temp = await Directory.systemTemp.createTemp('mmcut-mt');
    addTearDown(() => temp.delete(recursive: true));
    Future<void> gen(List<String> args) async {
      final r = await Process.run('ffmpeg', ['-y', '-v', 'error', ...args]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }

    final input = '${temp.path}/in.mp4';
    await gen([
      '-f',
      'lavfi',
      '-i',
      'testsrc2=size=320x240:rate=30:duration=4',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=4',
      '-c:v',
      'libx264',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-shortest',
      input,
    ]);
    final music = '${temp.path}/music.mp3';
    await gen([
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=220:duration=1',
      '-c:a',
      'libmp3lame',
      music,
    ]);
    final voice = '${temp.path}/voice.wav';
    await gen([
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=880:duration=1',
      '-c:a',
      'pcm_s16le',
      voice,
    ]);
    final assPath = '${temp.path}/captions.ass';
    await File(assPath).writeAsString(
      core.captionsToAss([
        CaptionCue(
          id: 'c1',
          start: 0,
          end: 2,
          text: 'Hello world',
          words: [
            CaptionWord(text: 'Hello', start: 0, end: 0.8),
            CaptionWord(text: 'world', start: 0.9, end: 1.8),
          ],
        ),
      ], CaptionStylePreset.karaoke),
    );
    final out = '${temp.path}/out.mp4';
    final plan = core.exportPlan(
      [Clip(id: 'a', name: 'a', sourcePath: input, sourceDuration: 4)],
      ExportSettings(
        width: 320,
        height: 240,
        burnCaptions: true,
        captionStyle: CaptionStylePreset.karaoke,
        audioTracks: [
          AudioTrack(id: 'm', name: 'm', sourcePath: music, volume: 0.4),
          AudioTrack(
            id: 'v',
            name: 'v',
            sourcePath: voice,
            kind: AudioTrackKind.voice,
            startOffset: 2,
            loop: false,
          ),
        ],
      ),
      out,
      burnInSrtPath: assPath,
    );
    final run = await Process.run(plan.first, plan.skip(1).toList());
    expect(run.exitCode, 0, reason: '${run.stderr}');
    expect(await File(out).length(), greaterThan(0));
  });
}
