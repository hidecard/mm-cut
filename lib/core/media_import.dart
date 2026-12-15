/// Real media import (stage 2).
///
/// Picking uses file_picker (see `file_picker_media_picker.dart`).
/// Duration probing reads real container metadata — MP4/MOV `mvhd`
/// timescale/duration and WAV `fmt `/`data` chunks — and returns null
/// when it cannot determine a duration. A [Clip] is only created once a
/// probe returns a real duration; durations are never fabricated.
/// Containers the probe does not understand yet (MKV/WebM/MP3/…) are
/// blocked with a clear UI message until the FFmpeg/ffprobe stage.
library;

import 'dart:typed_data';

import 'models.dart';

enum MediaKind { video, audio, image, unknown }

const Set<String> _videoExtensions = {
  'mp4',
  'mov',
  'mkv',
  'webm',
  'avi',
  'm4v',
  '3gp',
};
const Set<String> _audioExtensions = {
  'mp3',
  'wav',
  'm4a',
  'aac',
  'ogg',
  'flac',
};
const Set<String> _imageExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif'};

MediaKind mediaKindForPath(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return MediaKind.unknown;
  final ext = path.substring(dot + 1).toLowerCase();
  if (_videoExtensions.contains(ext)) return MediaKind.video;
  if (_audioExtensions.contains(ext)) return MediaKind.audio;
  if (_imageExtensions.contains(ext)) return MediaKind.image;
  return MediaKind.unknown;
}

/// A media file the user picked from their device.
///
/// On native platforms [path] is a real file path. On web there is no
/// file path: [path] may be a blob URL and [bytes] carries the content
/// (file_picker loads it), which the probe parses directly.
class MediaSource {
  MediaSource({required this.path, String? name, this.sizeBytes, this.bytes})
    : name = name ?? path.split(RegExp(r'[/\\]')).last;

  final String path;
  final String name;
  final int? sizeBytes;
  final Uint8List? bytes;

  MediaKind get kind => mediaKindForPath(name);
  bool get isDemo => path.startsWith('demo://');
}

/// Picks a media file from the device.
abstract class MediaPicker {
  /// Picked video (or null when the user cancels).
  Future<MediaSource?> pickVideo();
}

/// Honest placeholder for builds/tests without a platform picker.
class UnavailableMediaPicker implements MediaPicker {
  const UnavailableMediaPicker();

  @override
  Future<MediaSource?> pickVideo() async {
    throw StateError(
      'Real media import is not wired in this build yet — '
      'the demo project is shown instead.',
    );
  }
}

/// Probes real media metadata (duration first).
abstract class MediaProbe {
  /// Real duration in seconds, or null when it cannot be determined.
  /// Implementations must never guess a duration.
  Future<double?> probeDurationSeconds(MediaSource source);
}

class UnavailableMediaProbe implements MediaProbe {
  const UnavailableMediaProbe();

  @override
  Future<double?> probeDurationSeconds(MediaSource source) async => null;
}

/// Probe over in-memory bytes (web picks). Unknown container → null.
class BytesMediaProbe implements MediaProbe {
  const BytesMediaProbe();

  @override
  Future<double?> probeDurationSeconds(MediaSource source) async {
    final bytes = source.bytes;
    if (bytes == null || bytes.isEmpty) return null;
    return probeDurationFromBytes(bytes);
  }
}

/// Duration from container bytes, or null when unknown. Tries MP4/MOV
/// `mvhd` first, then WAV chunks. Pure and unit-tested with synthetic
/// containers; never guesses.
double? probeDurationFromBytes(Uint8List bytes) =>
    parseMp4DurationSeconds(bytes) ?? parseWavDurationSeconds(bytes);

int _u32be(Uint8List b, int o) =>
    (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

int _u64be(Uint8List b, int o) => (_u32be(b, o) << 32) | _u32be(b, o + 4);

String _boxType(Uint8List b, int o) =>
    String.fromCharCodes(b.sublist(o, o + 4));

/// Parse an `mvhd` box payload (starting at version/flags) into seconds.
double? parseMvhdPayload(Uint8List b, int offset, int length) {
  if (length < 4 || offset + 4 > b.length) return null;
  final version = b[offset];
  if (version == 1) {
    // version/flags(4) + creation(8) + modification(8) + timescale(4)
    // + duration(8)
    if (length < 32 || offset + 32 > b.length) return null;
    final timescale = _u32be(b, offset + 20);
    final duration = _u64be(b, offset + 24);
    if (timescale <= 0 || duration <= 0) return null;
    return duration / timescale;
  }
  if (version == 0) {
    // version/flags(4) + creation(4) + modification(4) + timescale(4)
    // + duration(4)
    if (length < 20 || offset + 20 > b.length) return null;
    final timescale = _u32be(b, offset + 12);
    final duration = _u32be(b, offset + 16);
    if (timescale <= 0 || duration <= 0) return null;
    return duration / timescale;
  }
  return null;
}

/// Scan ISO-BMFF boxes in [bytes] for `moov/mvhd`. Handles 32-bit,
/// 64-bit (size==1) and to-EOF (size==0) box sizes. Returns null when
/// there is no readable mvhd — e.g. truncated or non-MP4 input.
double? parseMp4DurationSeconds(Uint8List bytes) {
  double? scan(int start, int end, int depth) {
    var offset = start;
    while (offset + 8 <= end && offset + 8 <= bytes.length) {
      var size = _u32be(bytes, offset);
      final type = _boxType(bytes, offset + 4);
      var header = 8;
      if (size == 1) {
        if (offset + 16 > bytes.length) return null;
        size = _u64be(bytes, offset + 8);
        header = 16;
      } else if (size == 0) {
        size = end - offset;
      }
      if (size < header) return null;
      final boxEnd = offset + size;
      if (type == 'mvhd') {
        return parseMvhdPayload(bytes, offset + header, size - header);
      }
      if (type == 'moov' && depth == 0) {
        final innerEnd = boxEnd <= bytes.length ? boxEnd : bytes.length;
        final found = scan(offset + header, innerEnd, depth + 1);
        if (found != null) return found;
      }
      if (boxEnd <= offset) return null;
      offset = boxEnd;
    }
    return null;
  }

  if (bytes.length < 8) return null;
  return scan(0, bytes.length, 0);
}

int _u32le(Uint8List b, int o) =>
    b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);

/// WAV duration from `fmt ` byte-rate and `data` chunk size.
double? parseWavDurationSeconds(Uint8List bytes) {
  if (bytes.length < 44) return null;
  if (_boxType(bytes, 0) != 'RIFF' || _boxType(bytes, 8) != 'WAVE') {
    return null;
  }
  int? byteRate;
  int? dataSize;
  var offset = 12;
  while (offset + 8 <= bytes.length) {
    final type = _boxType(bytes, offset);
    final size = _u32le(bytes, offset + 4);
    if (size < 0) return null;
    if (type == 'fmt ' && size >= 16 && offset + 8 + 16 <= bytes.length) {
      byteRate = _u32le(bytes, offset + 8 + 8);
    } else if (type == 'data') {
      // Clamp to bytes actually present (streaming WAVs may overstate).
      final available = bytes.length - (offset + 8);
      dataSize = size <= available ? size : available;
      break;
    }
    offset += 8 + size + (size.isOdd ? 1 : 0);
  }
  if (byteRate == null || byteRate <= 0 || dataSize == null || dataSize <= 0) {
    return null;
  }
  return dataSize / byteRate;
}

/// Builds a timeline [Clip] from a picked [source] and its probed
/// [durationSeconds]. Throws when the duration is unknown/invalid rather
/// than fabricating one.
Clip clipFromSource(
  MediaSource source,
  double? durationSeconds, {
  required String id,
}) {
  if (durationSeconds == null ||
      !durationSeconds.isFinite ||
      durationSeconds <= 0) {
    throw StateError(
      'Cannot import ${source.name}: real duration is unknown '
      '(probe returned $durationSeconds).',
    );
  }
  return Clip(
    id: id,
    name: source.name,
    sourcePath: source.path,
    sourceDuration: durationSeconds,
  );
}
