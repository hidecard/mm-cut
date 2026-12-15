import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/media_import.dart';
import 'package:mm_cut/core/media_probe_io.dart';

Uint8List box(String type, List<int> payload) {
  final size = 8 + payload.length;
  return Uint8List.fromList([
    (size >> 24) & 0xff,
    (size >> 16) & 0xff,
    (size >> 8) & 0xff,
    size & 0xff,
    ...type.codeUnits,
    ...payload,
  ]);
}

Uint8List u32be(int v) => Uint8List.fromList([
  (v >> 24) & 0xff,
  (v >> 16) & 0xff,
  (v >> 8) & 0xff,
  v & 0xff,
]);

Uint8List mvhdV0(int timescale, int duration) => box('mvhd', [
  0, 0, 0, 0, // version/flags
  ...u32be(0), // creation
  ...u32be(0), // modification
  ...u32be(timescale),
  ...u32be(duration),
  ...List.filled(80, 0),
]);

Uint8List syntheticMp4({int timescale = 600, int duration = 7200}) {
  final ftyp = box(
    'ftyp',
    'isom'.codeUnits + [0, 0, 0, 0] + 'isomiso2'.codeUnits,
  );
  final mdat = box('mdat', List.filled(100, 7));
  final moov = box('moov', mvhdV0(timescale, duration));
  // moov after mdat, like many phone recordings.
  return Uint8List.fromList([...ftyp, ...mdat, ...moov]);
}

Uint8List syntheticWav({int byteRate = 176400, int dataBytes = 352800}) {
  List<int> u32le(int v) => [
    v & 0xff,
    (v >> 8) & 0xff,
    (v >> 16) & 0xff,
    (v >> 24) & 0xff,
  ];
  List<int> u16le(int v) => [v & 0xff, (v >> 8) & 0xff];
  final fmt = <int>[
    ...'fmt '.codeUnits,
    ...u32le(16),
    ...u16le(1), // PCM
    ...u16le(2), // channels
    ...u32le(44100),
    ...u32le(byteRate),
    ...u16le(4),
    ...u16le(16),
  ];
  final data = <int>[
    ...'data'.codeUnits,
    ...u32le(dataBytes),
    ...List.filled(dataBytes, 0),
  ];
  final body = <int>[...'WAVE'.codeUnits, ...fmt, ...data];
  return Uint8List.fromList([
    ...'RIFF'.codeUnits,
    ...u32le(body.length),
    ...body,
  ]);
}

void main() {
  test('MP4 mvhd duration is read from real metadata', () {
    // 7200 units at timescale 600 = 12 seconds.
    expect(parseMp4DurationSeconds(syntheticMp4()), 12.0);
    expect(
      probeDurationFromBytes(syntheticMp4(timescale: 1000, duration: 5500)),
      5.5,
    );
  });

  test('WAV duration from fmt byte-rate and data size', () {
    expect(parseWavDurationSeconds(syntheticWav()), 2.0);
  });

  test('unknown/truncated containers return null, never a guess', () {
    expect(probeDurationFromBytes(Uint8List.fromList([1, 2, 3])), isNull);
    expect(
      probeDurationFromBytes(
        Uint8List.fromList('not a video at all........'.codeUnits),
      ),
      isNull,
    );
    // mvhd with zero timescale is invalid, not zero-length media.
    expect(parseMp4DurationSeconds(syntheticMp4(timescale: 0)), isNull);
    // Truncated moov.
    final full = syntheticMp4();
    expect(parseMp4DurationSeconds(full.sublist(0, full.length - 100)), isNull);
  });

  test('IoMediaProbe seeks moov at end of a real file', () async {
    final dir = await Directory.systemTemp.createTemp('mmcut_probe');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/clip.mp4');
    await file.writeAsBytes(syntheticMp4());
    const probe = IoMediaProbe();
    expect(
      await probe.probeDurationSeconds(MediaSource(path: file.path)),
      12.0,
    );
    expect(
      await probe.probeDurationSeconds(
        MediaSource(path: '${dir.path}/missing.mp4'),
      ),
      isNull,
    );
  });

  test('clipFromSource refuses unknown duration', () {
    final source = MediaSource(path: '/tmp/movie.mkv');
    expect(() => clipFromSource(source, null, id: 'x'), throwsStateError);
    expect(() => clipFromSource(source, 0, id: 'x'), throwsStateError);
    final clip = clipFromSource(source, 30, id: 'x');
    expect(clip.sourceDuration, 30);
    expect(clip.name, 'movie.mkv');
  });
}
