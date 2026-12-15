/// Bundled music library: license-free procedural loops.
///
/// Every loop is synthesised on-device from chord/note recipes in
/// this file (sine harmonics + envelopes) and written as a WAV into
/// the cache on demand. There is no copyrighted audio and nothing
/// is downloaded; the trade-off, stated in the UI, is that these
/// are simple synth loops, not studio recordings. Because Mm Cut
/// generates them, they can be used in exported videos freely.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Writes [loop] to a cache file and returns its path, or null
/// where file writing is unavailable (web).
typedef MusicLoopWriter = Future<String?> Function(BundledLoop loop);

enum LoopStyle { pad, pluck, arp, pulse, bells, drone, lofi, bright }

class BundledLoop {
  const BundledLoop({
    required this.id,
    required this.name,
    required this.mood,
    required this.bpm,
    required this.bars,
    required this.style,
    required this.rootMidi,
    required this.progression,
    this.minor = false,
  });

  final String id;
  final String name;
  final String mood;
  final int bpm;
  final int bars;
  final LoopStyle style;

  /// MIDI note of the tonic (60 = middle C).
  final int rootMidi;

  /// Chord roots as semitone offsets from [rootMidi], one per bar
  /// (cycled if shorter than [bars]).
  final List<int> progression;
  final bool minor;

  double get durationSeconds => bars * 4 * 60 / bpm;
  String get fileName => 'mm-cut-loop-$id.wav';
}

/// The catalog. Progressions are generic public-domain chord
/// patterns (I–V–vi–IV etc.); melodies are generated arpeggios of
/// the chord tones, not copies of any song.
const bundledLoops = <BundledLoop>[
  BundledLoop(
    id: 'calm-pad',
    name: 'Calm Pad',
    mood: 'calm / vlog',
    bpm: 72,
    bars: 4,
    style: LoopStyle.pad,
    rootMidi: 57,
    progression: [0, -4, 3, -2],
  ),
  BundledLoop(
    id: 'upbeat-pluck',
    name: 'Upbeat Pluck',
    mood: 'upbeat / promo',
    bpm: 120,
    bars: 4,
    style: LoopStyle.pluck,
    rootMidi: 60,
    progression: [0, 7, 9, 5],
  ),
  BundledLoop(
    id: 'lofi-chords',
    name: 'Lo-fi Chords',
    mood: 'lo-fi / study',
    bpm: 80,
    bars: 4,
    style: LoopStyle.lofi,
    rootMidi: 53,
    progression: [0, 5, -2, 3],
    minor: true,
  ),
  BundledLoop(
    id: 'bright-arp',
    name: 'Bright Arp',
    mood: 'bright / tech',
    bpm: 128,
    bars: 4,
    style: LoopStyle.arp,
    rootMidi: 62,
    progression: [0, 9, 5, 7],
  ),
  BundledLoop(
    id: 'deep-pulse',
    name: 'Deep Pulse',
    mood: 'dark / cinematic',
    bpm: 90,
    bars: 4,
    style: LoopStyle.pulse,
    rootMidi: 45,
    progression: [0, 0, -2, 3],
    minor: true,
  ),
  BundledLoop(
    id: 'morning-bells',
    name: 'Morning Bells',
    mood: 'gentle / morning',
    bpm: 84,
    bars: 4,
    style: LoopStyle.bells,
    rootMidi: 64,
    progression: [0, 5, 9, 7],
  ),
  BundledLoop(
    id: 'focus-drone',
    name: 'Focus Drone',
    mood: 'focus / ambient',
    bpm: 60,
    bars: 2,
    style: LoopStyle.drone,
    rootMidi: 50,
    progression: [0, 7],
  ),
  BundledLoop(
    id: 'happy-strum',
    name: 'Happy Strum',
    mood: 'happy / travel',
    bpm: 112,
    bars: 4,
    style: LoopStyle.bright,
    rootMidi: 59,
    progression: [0, 5, 7, 5],
  ),
];

BundledLoop? bundledLoopById(String id) {
  for (final loop in bundledLoops) {
    if (loop.id == id) return loop;
  }
  return null;
}

const musicSampleRate = 44100;

double _freq(int midi) => 440 * math.pow(2, (midi - 69) / 12).toDouble();

/// Chord tones (semitone offsets) for one bar.
List<int> _chordTones(BundledLoop loop, int bar) {
  final root = loop.progression[bar % loop.progression.length];
  final third = loop.minor ? 3 : 4;
  return [root, root + third, root + 7, root + 12];
}

/// Renders [loop] to mono float samples in [-1, 1]. Note tails
/// wrap around the loop end, so `-stream_loop` repeats seamlessly
/// with no click. Deterministic: same loop, same samples.
Float64List renderLoopSamples(BundledLoop loop) {
  final total = (loop.durationSeconds * musicSampleRate).round();
  final out = Float64List(total);
  final beat = 60 / loop.bpm;

  void note(
    int midi,
    double startSec,
    double durSec, {
    double gain = 0.3,
    double attack = 0.01,
    double decayTau = 0.4,
    List<double> harmonics = const [1, 0.4, 0.15],
    bool sustain = false,
  }) {
    final f = _freq(midi);
    final start = (startSec * musicSampleRate).round();
    final len = (durSec * musicSampleRate).round();
    for (var i = 0; i < len; i++) {
      final t = i / musicSampleRate;
      final env = sustain
          ? math.min(1.0, t / attack) *
                math.min(1.0, (durSec - t) / (attack * 4))
          : math.min(1.0, t / attack) * math.exp(-t / decayTau);
      var s = 0.0;
      for (var h = 0; h < harmonics.length; h++) {
        s += harmonics[h] * math.sin(2 * math.pi * f * (h + 1) * t);
      }
      out[(start + i) % total] += gain * env * s;
    }
  }

  // Deterministic noise tick (hat) — LCG, no dart:math Random seed
  // dependence across runs.
  var lcg = 0x1234567;
  void hat(double startSec, double gain) {
    final start = (startSec * musicSampleRate).round();
    final len = (0.05 * musicSampleRate).round();
    var prev = 0.0;
    for (var i = 0; i < len; i++) {
      lcg = (lcg * 1103515245 + 12345) & 0x7fffffff;
      final white = lcg / 0x40000000 - 1;
      final hp = white - prev; // crude high-pass
      prev = white;
      out[(start + i) % total] +=
          gain * hp * math.exp(-i / (0.012 * musicSampleRate));
    }
  }

  for (var bar = 0; bar < loop.bars; bar++) {
    final barStart = bar * 4 * beat;
    final tones = _chordTones(loop, bar);
    final bass = loop.rootMidi - 12 + tones[0];
    switch (loop.style) {
      case LoopStyle.pad:
      case LoopStyle.drone:
        for (final tone in tones) {
          note(
            loop.rootMidi + tone,
            barStart,
            4 * beat,
            gain: 0.12,
            attack: beat * 0.8,
            sustain: true,
            harmonics: const [1, 0.25],
          );
        }
        note(
          bass,
          barStart,
          4 * beat,
          gain: 0.16,
          attack: beat * 0.5,
          sustain: true,
          harmonics: const [1, 0.2],
        );
      case LoopStyle.lofi:
        for (final tone in tones) {
          note(
            loop.rootMidi + tone,
            barStart,
            2 * beat,
            gain: 0.14,
            attack: 0.03,
            decayTau: beat,
            harmonics: const [1, 0.3, 0.05],
          );
          note(
            loop.rootMidi + tone,
            barStart + 2 * beat,
            2 * beat,
            gain: 0.12,
            attack: 0.03,
            decayTau: beat,
            harmonics: const [1, 0.3, 0.05],
          );
        }
        note(bass, barStart, 2 * beat, gain: 0.2, decayTau: beat);
        note(
          bass + 7,
          barStart + 2 * beat,
          2 * beat,
          gain: 0.16,
          decayTau: beat,
        );
        for (var e = 0; e < 8; e++) {
          hat(barStart + e * beat / 2, e.isEven ? 0.05 : 0.03);
        }
      case LoopStyle.pluck:
      case LoopStyle.bright:
        const pattern = [0, 1, 2, 3, 2, 1, 2, 3];
        for (var e = 0; e < 8; e++) {
          note(
            loop.rootMidi + tones[pattern[e]] + 12,
            barStart + e * beat / 2,
            beat / 2,
            gain: 0.22,
            decayTau: 0.18,
            harmonics: const [1, 0.5, 0.2],
          );
        }
        note(bass, barStart, beat, gain: 0.24, decayTau: 0.3);
        note(bass, barStart + 2 * beat, beat, gain: 0.24, decayTau: 0.3);
        note(bass + 7, barStart + 3 * beat, beat, gain: 0.18, decayTau: 0.3);
        for (var e = 0; e < 8; e++) {
          hat(barStart + e * beat / 2, e % 4 == 2 ? 0.09 : 0.04);
        }
      case LoopStyle.arp:
        const pattern = [0, 2, 1, 3, 0, 2, 1, 3, 0, 2, 1, 3, 2, 3, 1, 2];
        for (var s = 0; s < 16; s++) {
          note(
            loop.rootMidi + tones[pattern[s]] + 12,
            barStart + s * beat / 4,
            beat / 4,
            gain: 0.18,
            decayTau: 0.12,
            harmonics: const [1, 0.35],
          );
        }
        for (var b = 0; b < 4; b++) {
          note(bass, barStart + b * beat, beat, gain: 0.22, decayTau: 0.25);
          hat(barStart + b * beat + beat / 2, 0.07);
        }
      case LoopStyle.pulse:
        for (var e = 0; e < 8; e++) {
          note(
            bass,
            barStart + e * beat / 2,
            beat / 2,
            gain: 0.34,
            decayTau: 0.16,
            harmonics: const [1, 0.3],
          );
        }
        for (final tone in tones) {
          note(
            loop.rootMidi + tone + 12,
            barStart,
            4 * beat,
            gain: 0.05,
            attack: beat,
            sustain: true,
            harmonics: const [1, 0.15],
          );
        }
      case LoopStyle.bells:
        const pattern = [3, 2, 1, 2];
        for (var b = 0; b < 4; b++) {
          note(
            loop.rootMidi + tones[pattern[b]] + 12,
            barStart + b * beat,
            beat * 1.5,
            gain: 0.24,
            decayTau: 0.7,
            harmonics: const [1, 0.6, 0.25, 0.1],
          );
        }
        note(
          bass + 12,
          barStart,
          4 * beat,
          gain: 0.1,
          attack: beat * 0.6,
          sustain: true,
          harmonics: const [1, 0.2],
        );
    }
  }

  // Peak-normalise to 0.85 — no clipping, consistent loudness.
  var peak = 0.0;
  for (final s in out) {
    if (s.abs() > peak) peak = s.abs();
  }
  if (peak > 0) {
    final scale = 0.85 / peak;
    for (var i = 0; i < out.length; i++) {
      out[i] *= scale;
    }
  }
  return out;
}

/// Encodes mono float samples as 16-bit PCM WAV bytes.
Uint8List encodeWav(Float64List samples, {int sampleRate = musicSampleRate}) {
  final dataBytes = samples.length * 2;
  final bytes = ByteData(44 + dataBytes);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bytes.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  bytes.setUint32(40, dataBytes, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    bytes.setInt16(44 + i * 2, v, Endian.little);
  }
  return bytes.buffer.asUint8List();
}

Uint8List renderLoopWav(BundledLoop loop) => encodeWav(renderLoopSamples(loop));
