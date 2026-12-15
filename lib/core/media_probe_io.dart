/// Native (dart:io) media probe: reads real container metadata by
/// seeking box/chunk headers, so multi-GB videos are never loaded into
/// memory just to learn their duration.
library;

import 'dart:io';
import 'dart:typed_data';

import 'export_executor.dart';
import 'ffmpeg_export_executor_io.dart';
import 'ffmpeg_tools.dart';
import 'media_import.dart';

/// Default native probe: fast container parser first (MP4/MOV/WAV),
/// then ffprobe (when installed) for MKV/WebM/MP3/… — real metadata
/// only, durations are never guessed.
MediaProbe createDefaultMediaProbe() =>
    FfprobeMediaProbe(fallback: const IoMediaProbe());

/// ffprobe-backed probe for containers the built-in parser does not
/// understand. Falls back to [fallback] when ffprobe is missing or
/// reports no real duration.
class FfprobeMediaProbe extends MediaProbe {
  FfprobeMediaProbe({
    required this.fallback,
    FfmpegLocator? locator,
    ProcessStarter starter = ioProcessStarter,
    String? ffprobePathOverride,
  }) : _locator = locator ?? FfmpegLocator(),
       _starter = starter,
       _ffprobePathOverride = ffprobePathOverride;

  final MediaProbe fallback;
  final FfmpegLocator _locator;
  final ProcessStarter _starter;
  final String? _ffprobePathOverride;

  @override
  Future<double?> probeDurationSeconds(MediaSource source) async =>
      (await probeInfo(source)).durationSeconds;

  /// ffprobe (when located) answers duration + audio/video presence
  /// for every container; the container parser fills any gaps.
  @override
  Future<MediaInfo> probeInfo(MediaSource source) async {
    FfprobeInfo? probed;
    if (!source.isDemo) {
      final ffprobe = _ffprobePathOverride ?? _locator.locate('ffprobe');
      if (ffprobe != null) {
        try {
          final handle = await _starter(ffprobe, ffprobeArgs(source.path));
          final stdoutFuture = handle.stdoutLines.join('\n');
          final stderrDrained = handle.stderrLines.drain<void>();
          final exitCode = await handle.exitCode;
          final stdout = await stdoutFuture;
          await stderrDrained;
          if (exitCode == 0) probed = parseFfprobeJson(stdout);
        } catch (_) {
          probed = null;
        }
      }
    }
    if (probed?.durationSeconds != null) {
      return MediaInfo(
        durationSeconds: probed!.durationSeconds,
        hasAudio: probed.hasAudio,
        hasVideo: probed.hasVideo,
      );
    }
    final fromContainer = await fallback.probeInfo(source);
    return MediaInfo(
      durationSeconds: fromContainer.durationSeconds,
      hasAudio: probed?.hasAudio ?? fromContainer.hasAudio,
      hasVideo: probed?.hasVideo ?? fromContainer.hasVideo,
    );
  }
}

class IoMediaProbe extends MediaProbe {
  const IoMediaProbe();

  @override
  Future<double?> probeDurationSeconds(MediaSource source) async {
    // Bytes already in memory (small files / tests) parse directly.
    final bytes = source.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return probeDurationFromBytes(bytes);
    }
    if (source.isDemo) return null;
    final file = File(source.path);
    RandomAccessFile? raf;
    try {
      if (!await file.exists()) return null;
      raf = await file.open();
      final length = await raf.length();
      return await _probeMp4(raf, length) ?? await _probeWav(raf, length);
    } catch (_) {
      return null;
    } finally {
      await raf?.close();
    }
  }

  @override
  Future<MediaInfo> probeInfo(MediaSource source) async {
    final bytes = source.bytes;
    if (bytes != null && bytes.isNotEmpty) return probeInfoFromBytes(bytes);
    final duration = await probeDurationSeconds(source);
    if (source.isDemo) return MediaInfo(durationSeconds: duration);
    // WAV is audio-only by definition.
    if (source.name.toLowerCase().endsWith('.wav')) {
      return MediaInfo(
        durationSeconds: duration,
        hasAudio: duration == null ? null : true,
        hasVideo: duration == null ? null : false,
      );
    }
    // MP4/MOV: read the moov box (capped) and scan hdlr handlers.
    final handlers = await _mp4Handlers(source.path);
    if (handlers.isEmpty) return MediaInfo(durationSeconds: duration);
    return MediaInfo(
      durationSeconds: duration,
      hasAudio: handlers.contains('soun'),
      hasVideo: handlers.contains('vide'),
    );
  }

  Future<Set<String>> _mp4Handlers(String path) async {
    RandomAccessFile? raf;
    try {
      final file = File(path);
      if (!await file.exists()) return const {};
      raf = await file.open();
      final length = await raf.length();
      var offset = 0;
      while (offset + 8 <= length) {
        final head = await _readAt(raf, offset, 8);
        if (head == null) return const {};
        var size = _u32be(head, 0);
        final type = String.fromCharCodes(head.sublist(4, 8));
        var header = 8;
        if (size == 1) {
          final ext = await _readAt(raf, offset + 8, 8);
          if (ext == null) return const {};
          size = (_u32be(ext, 0) << 32) | _u32be(ext, 4);
          header = 16;
        } else if (size == 0) {
          size = length - offset;
        }
        if (size < header) return const {};
        if (type == 'moov') {
          // moov is metadata; cap the read so a malformed huge box
          // cannot exhaust memory. Handlers live near its start.
          final want = size.clamp(0, 16 * 1024 * 1024);
          final moov = await _readAt(raf, offset, want);
          if (moov == null) return const {};
          return mp4HandlerTypes(moov);
        }
        offset += size;
      }
      return const {};
    } catch (_) {
      return const {};
    } finally {
      await raf?.close();
    }
  }

  Future<Uint8List?> _readAt(RandomAccessFile raf, int pos, int count) async {
    await raf.setPosition(pos);
    final data = await raf.read(count);
    return data.length == count ? data : null;
  }

  /// Walk top-level boxes; descend into `moov` to find `mvhd`.
  Future<double?> _probeMp4(RandomAccessFile raf, int fileLength) async {
    var offset = 0;
    while (offset + 8 <= fileLength) {
      final head = await _readAt(raf, offset, 8);
      if (head == null) return null;
      var size = _u32be(head, 0);
      final type = String.fromCharCodes(head.sublist(4, 8));
      var header = 8;
      if (size == 1) {
        final ext = await _readAt(raf, offset + 8, 8);
        if (ext == null) return null;
        size = (_u32be(ext, 0) << 32) | _u32be(ext, 4);
        header = 16;
      } else if (size == 0) {
        size = fileLength - offset;
      }
      if (size < header) return null;
      if (type == 'moov') {
        return _probeMoovChildren(raf, offset + header, offset + size);
      }
      // First box of a real MP4/MOV is ftyp/styp/free/skip/mdat/moov;
      // anything else means this is not ISO-BMFF.
      if (offset == 0 &&
          !const {
            'ftyp',
            'styp',
            'free',
            'skip',
            'mdat',
            'wide',
          }.contains(type)) {
        return null;
      }
      offset += size;
    }
    return null;
  }

  Future<double?> _probeMoovChildren(
    RandomAccessFile raf,
    int start,
    int end,
  ) async {
    var offset = start;
    while (offset + 8 <= end) {
      final head = await _readAt(raf, offset, 8);
      if (head == null) return null;
      var size = _u32be(head, 0);
      final type = String.fromCharCodes(head.sublist(4, 8));
      var header = 8;
      if (size == 1) {
        final ext = await _readAt(raf, offset + 8, 8);
        if (ext == null) return null;
        size = (_u32be(ext, 0) << 32) | _u32be(ext, 4);
        header = 16;
      } else if (size == 0) {
        size = end - offset;
      }
      if (size < header) return null;
      if (type == 'mvhd') {
        final payloadLength = size - header;
        if (payloadLength > 4096) return null;
        final payload = await _readAt(raf, offset + header, payloadLength);
        if (payload == null) return null;
        return parseMvhdPayload(payload, 0, payloadLength);
      }
      offset += size;
    }
    return null;
  }

  Future<double?> _probeWav(RandomAccessFile raf, int fileLength) async {
    if (fileLength < 44) return null;
    final head = await _readAt(raf, 0, 12);
    if (head == null) return null;
    if (String.fromCharCodes(head.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(head.sublist(8, 12)) != 'WAVE') {
      return null;
    }
    int? byteRate;
    var offset = 12;
    while (offset + 8 <= fileLength) {
      final chunk = await _readAt(raf, offset, 8);
      if (chunk == null) return null;
      final type = String.fromCharCodes(chunk.sublist(0, 4));
      final size = _u32le(chunk, 4);
      if (type == 'fmt ' && size >= 16) {
        final fmt = await _readAt(raf, offset + 8, 16);
        if (fmt == null) return null;
        byteRate = _u32le(fmt, 8);
      } else if (type == 'data') {
        final available = fileLength - (offset + 8);
        final dataSize = size <= available ? size : available;
        if (byteRate == null || byteRate <= 0 || dataSize <= 0) return null;
        return dataSize / byteRate;
      }
      offset += 8 + size + (size.isOdd ? 1 : 0);
    }
    return null;
  }

  int _u32be(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  int _u32le(Uint8List b, int o) =>
      b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
}
