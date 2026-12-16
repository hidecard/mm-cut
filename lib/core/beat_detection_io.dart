/// Native beat analysis: WAV files are parsed directly; other
/// formats are decoded to raw PCM by the located FFmpeg (bundled
/// on Android/Windows/Linux). No FFmpeg + non-WAV = honest error.
library;

import 'dart:io';
import 'dart:typed_data';

import 'beat_detection.dart';
import 'sidecar.dart';
import 'sidecar_io.dart';

class NativeBeatAnalyzer implements BeatAnalyzer {
  NativeBeatAnalyzer({SidecarLocator? locator})
    : _locator = locator ?? SidecarLocator();

  final SidecarLocator _locator;

  @override
  bool get isAvailable => true;

  @override
  String get statusLabel => 'WAV analysed directly; other formats need FFmpeg.';

  @override
  Future<List<double>> beatsFor(String sourcePath) async {
    final file = File(sourcePath);
    if (!await file.exists()) {
      throw StateError('Music file not found: $sourcePath');
    }
    if (sourcePath.toLowerCase().endsWith('.wav')) {
      final parsed = parseWavPcm16(await file.readAsBytes());
      if (parsed != null) {
        return detectBeats(parsed.samples, parsed.sampleRate);
      }
      // Fall through to FFmpeg for float/24-bit WAV.
    }
    final ffmpeg = _locator.locate(SidecarTool.ffmpeg);
    if (ffmpeg == null) {
      throw StateError(
        'Beat detection for this format needs FFmpeg. '
        '${sidecarNotFoundMessage(SidecarTool.ffmpeg)}',
      );
    }
    const rate = 22050;
    final result = await Process.run(ffmpeg, [
      '-v',
      'error',
      '-i',
      sourcePath,
      '-vn',
      '-ac',
      '1',
      '-ar',
      '$rate',
      '-f',
      's16le',
      '-',
    ], stdoutEncoding: null);
    if (result.exitCode != 0) {
      throw StateError('FFmpeg could not decode this music file.');
    }
    final bytes = result.stdout as List<int>;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final count = bytes.length ~/ 2;
    final samples = Float64List(count);
    for (var i = 0; i < count; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return detectBeats(samples, rate);
  }
}

BeatAnalyzer createDefaultBeatAnalyzer() => NativeBeatAnalyzer();
