import 'package:flutter/material.dart';

import 'preview_player.dart';

/// Web: browsers cannot open local file paths (video_player_web
/// needs a network/blob URL, and imported media here is a local
/// path), so decoded playback is honestly unavailable and the
/// editor falls back to the thumbnail preview.
class _UnavailablePreviewPlayer implements PreviewPlayerController {
  @override
  bool get isReady => false;

  @override
  String? get openedPath => null;

  @override
  Duration get position => Duration.zero;

  @override
  Future<void> open(String path) async => throw UnsupportedError(
    'decoded playback of local files is not available on web',
  );

  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(Duration position) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> dispose() async {}

  @override
  Widget buildView(BuildContext context, {required bool crop}) =>
      const SizedBox.shrink();
}

PreviewPlayerController createDefaultPreviewPlayer() =>
    _UnavailablePreviewPlayer();
