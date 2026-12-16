/// Beat markers from a music track: simple energy-onset detection.
///
/// Frames of 20ms RMS energy are compared with the recent local
/// average; a sharp rise (kick / note attack) above an adaptive
/// threshold, at least 250ms after the previous marker, becomes a
/// beat. This is deliberately simple and honest — it finds strong
/// onsets, it is not a tempo tracker, and quiet/legato music may
/// produce few or no markers (the UI says so instead of inventing
/// a grid).
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Analyses a music file and returns beat times in seconds
/// (relative to the file start). Throws with a readable reason
/// when the file cannot be decoded on this platform.
abstract class BeatAnalyzer {
  bool get isAvailable;
  String get statusLabel;
  Future<List<double>> beatsFor(String sourcePath);
}

class UnavailableBeatAnalyzer implements BeatAnalyzer {
  const UnavailableBeatAnalyzer(this.statusLabel);
  @override
  final String statusLabel;
  @override
  bool get isAvailable => false;
  @override
  Future<List<double>> beatsFor(String sourcePath) async =>
      throw StateError(statusLabel);
}

/// Detect beat onsets in mono [samples] (-1..1) at [sampleRate].
List<double> detectBeats(Float64List samples, int sampleRate) {
  if (sampleRate <= 0 || samples.length < sampleRate ~/ 2) return const [];
  const hopSeconds = 0.02;
  final hop = math.max(1, (sampleRate * hopSeconds).round());
  final frames = samples.length ~/ hop;
  if (frames < 10) return const [];
  final energy = Float64List(frames);
  for (var f = 0; f < frames; f++) {
    var sum = 0.0;
    final start = f * hop;
    for (var i = 0; i < hop; i++) {
      final s = samples[start + i];
      sum += s * s;
    }
    energy[f] = math.sqrt(sum / hop);
  }
  // Novelty: positive energy rise over the previous frame.
  final novelty = Float64List(frames);
  for (var f = 1; f < frames; f++) {
    novelty[f] = math.max(0, energy[f] - energy[f - 1]);
  }
  final sorted = [...novelty]..sort();
  final median = sorted[frames ~/ 2];
  final peak = sorted.last;
  // Adaptive threshold: well above typical rises, a fraction of
  // the strongest attack (sparse clicks have a near-zero p90, so
  // percentile-only thresholds would miss them entirely).
  // Silence/flat audio yields no beats.
  final threshold = math.max(median * 3, peak * 0.18);
  if (threshold <= 0 || peak <= 0.01) return const [];
  const minGapFrames = 15; // 300ms — faster than 200 BPM is noise.
  final beats = <double>[];
  var lastFrame = -minGapFrames;
  // A hit exactly at file start has no previous frame to rise
  // from; a loud first frame that decays is a beat at 0.
  if (energy[0] > 0.1 && energy[0] >= energy[1]) {
    beats.add(0);
    lastFrame = 0;
  }
  for (var f = 1; f < frames - 1; f++) {
    if (f - lastFrame < minGapFrames) continue;
    if (novelty[f] < threshold) continue;
    // The frame must also stand out from the recent level, so
    // sustained pads/drones (slow harmonic beating) do not
    // produce a marker every min-gap.
    final windowStart = math.max(0, f - 25);
    var localSum = 0.0;
    for (var i = windowStart; i < f; i++) {
      localSum += energy[i];
    }
    final localAvg = localSum / math.max(1, f - windowStart);
    if (energy[f] < localAvg * 1.35 + 0.015) continue;
    // Local peak of novelty.
    if (novelty[f] < novelty[f - 1] || novelty[f] < novelty[f + 1]) {
      continue;
    }
    beats.add(f * hopSeconds);
    lastFrame = f;
  }
  return beats;
}

/// Parse 16-bit PCM WAV bytes (mono or stereo) to mono samples.
/// Returns null for anything else (compressed, float, truncated) —
/// callers fall back to FFmpeg decoding instead of guessing.
({Float64List samples, int sampleRate})? parseWavPcm16(Uint8List bytes) {
  if (bytes.length < 44) return null;
  final data = ByteData.sublistView(bytes);
  String tag(int o) => String.fromCharCodes(bytes.sublist(o, o + 4));
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  var offset = 12;
  int? channels;
  int? sampleRate;
  int? bits;
  int? audioFormat;
  while (offset + 8 <= bytes.length) {
    final id = tag(offset);
    final size = data.getUint32(offset + 4, Endian.little);
    final body = offset + 8;
    if (id == 'fmt ' && size >= 16 && body + 16 <= bytes.length) {
      audioFormat = data.getUint16(body, Endian.little);
      channels = data.getUint16(body + 2, Endian.little);
      sampleRate = data.getUint32(body + 4, Endian.little);
      bits = data.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      if (audioFormat != 1 ||
          bits != 16 ||
          channels == null ||
          channels < 1 ||
          channels > 2 ||
          sampleRate == null ||
          sampleRate <= 0) {
        return null;
      }
      final available = math.min(size, bytes.length - body);
      final frameBytes = 2 * channels;
      final count = available ~/ frameBytes;
      final samples = Float64List(count);
      for (var i = 0; i < count; i++) {
        var sum = 0;
        for (var c = 0; c < channels; c++) {
          sum += data.getInt16(body + i * frameBytes + c * 2, Endian.little);
        }
        samples[i] = sum / channels / 32768.0;
      }
      return (samples: samples, sampleRate: sampleRate);
    }
    offset = body + size + (size.isOdd ? 1 : 0);
  }
  return null;
}

/// All beat times on the timeline for a track starting at [offset],
/// repeating every [loopDuration] when the track loops, clipped to
/// [totalDuration].
List<double> timelineBeats({
  required List<double> markers,
  required double offset,
  required bool loop,
  required double? loopDuration,
  required double totalDuration,
}) {
  final out = <double>[];
  if (markers.isEmpty || totalDuration <= 0) return out;
  final period = (loop && loopDuration != null && loopDuration > 0)
      ? loopDuration
      : null;
  var cycleStart = offset;
  while (cycleStart < totalDuration) {
    for (final m in markers) {
      final t = cycleStart + m;
      if (t >= 0 && t < totalDuration) out.add(t);
    }
    if (period == null) break;
    cycleStart += period;
  }
  out.sort();
  return out;
}

/// Nearest timeline beat to [playhead], or null when none exists.
double? nearestBeat(List<double> beats, double playhead) {
  double? best;
  for (final b in beats) {
    if (best == null || (b - playhead).abs() < (best - playhead).abs()) {
      best = b;
    }
  }
  return best;
}
