/// Media import preparation (stage 2, step: real media import).
///
/// The editor currently ships with clearly-labelled demo clips. This file
/// defines the boundaries real import will use — a file-picker abstraction
/// and a duration-probing interface — without inventing fake durations:
/// a [Clip] is only created once a probe returns a real duration.
library;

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
class MediaSource {
  MediaSource({required this.path, String? name})
    : name = name ?? path.split(RegExp(r'[/\\]')).last;

  final String path;
  final String name;

  MediaKind get kind => mediaKindForPath(path);
  bool get isDemo => path.startsWith('demo://');
}

/// Picks a media file from the device. Real implementations arrive with
/// the platform file-picker wiring; see [UnavailableMediaPicker].
abstract class MediaPicker {
  Future<MediaSource?> pickVideo();
}

/// Honest placeholder until the platform picker is wired.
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

/// Probes real media metadata (duration first). Implementations will use
/// the bundled FFmpeg/ffprobe or platform media APIs in stage 2.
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
