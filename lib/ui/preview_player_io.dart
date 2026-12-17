import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:video_player/video_player.dart';

import 'preview_player.dart';

/// Native decoded playback via the platform decoder
/// (`video_player`: ExoPlayer on Android, AVFoundation on
/// iOS/macOS). Windows/Linux use [MediaKitPreviewController].
class VideoPlayerPreviewController implements PreviewPlayerController {
  VideoPlayerController? _controller;
  String? _openedPath;

  @override
  bool get isReady => _controller?.value.isInitialized ?? false;

  @override
  String? get openedPath => isReady ? _openedPath : null;

  @override
  Duration get position => _controller?.value.position ?? Duration.zero;

  @override
  Future<void> open(String path) async {
    await _controller?.dispose();
    _controller = null;
    _openedPath = null;
    final controller = VideoPlayerController.file(File(path));
    try {
      await controller.initialize();
    } catch (_) {
      await controller.dispose();
      rethrow;
    }
    if (controller.value.hasError) {
      final message = controller.value.errorDescription ?? 'decode error';
      await controller.dispose();
      throw StateError(message);
    }
    _controller = controller;
    _openedPath = path;
  }

  @override
  Future<void> play() async => _controller?.play();

  @override
  Future<void> pause() async => _controller?.pause();

  @override
  Future<void> seekTo(Duration position) async => _controller?.seekTo(position);

  @override
  Future<void> setSpeed(double speed) async =>
      _controller?.setPlaybackSpeed(speed);

  @override
  Future<void> setVolume(double volume) async => _controller?.setVolume(volume);

  @override
  Future<void> dispose() async {
    await _controller?.dispose();
    _controller = null;
    _openedPath = null;
  }

  @override
  Widget buildView(BuildContext context, {required bool crop}) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    final size = controller.value.size;
    final video = VideoPlayer(controller);
    if (size.width <= 0 || size.height <= 0) return video;
    // Fill the preview frame like export pad/crop: contain keeps
    // the whole picture (letterbox), cover fills and crops.
    return FittedBox(
      fit: crop ? BoxFit.cover : BoxFit.contain,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(width: size.width, height: size.height, child: video),
    );
  }
}

/// Windows/Linux decoded playback via media_kit (libmpv, bundled
/// by media_kit_libs_windows_video / media_kit_libs_linux).
/// Android/iOS/macOS never construct this, so their packages and
/// decoder path are unchanged. Any libmpv failure throws from
/// [open] and the editor falls back to thumbnails with the reason.
class MediaKitPreviewController implements PreviewPlayerController {
  Player? _player;
  VideoController? _video;
  String? _openedPath;
  bool _ready = false;
  static bool _initialized = false;

  @override
  bool get isReady => _ready;

  @override
  String? get openedPath => _ready ? _openedPath : null;

  @override
  Duration get position => _player?.state.position ?? Duration.zero;

  @override
  Future<void> open(String path) async {
    await dispose();
    if (!_initialized) {
      MediaKit.ensureInitialized();
      _initialized = true;
    }
    final player = Player();
    final video = VideoController(player);
    try {
      await player.open(Media(path), play: false);
      // libmpv reports load failure on the error stream / zero
      // duration for undecodable files; wait briefly for either.
      final error = await player.stream.error
          .first
          .timeout(const Duration(milliseconds: 300), onTimeout: () => '');
      if (error.isNotEmpty) throw StateError(error);
    } catch (_) {
      await player.dispose();
      rethrow;
    }
    _player = player;
    _video = video;
    _openedPath = path;
    _ready = true;
  }

  @override
  Future<void> play() async => _player?.play();

  @override
  Future<void> pause() async => _player?.pause();

  @override
  Future<void> seekTo(Duration position) async => _player?.seek(position);

  @override
  Future<void> setSpeed(double speed) async => _player?.setRate(speed);

  @override
  Future<void> setVolume(double volume) async =>
      _player?.setVolume(volume.clamp(0.0, 1.0) * 100);

  @override
  Future<void> dispose() async {
    _ready = false;
    _openedPath = null;
    _video = null;
    await _player?.dispose();
    _player = null;
  }

  @override
  Widget buildView(BuildContext context, {required bool crop}) {
    final video = _video;
    if (video == null || !_ready) return const SizedBox.shrink();
    return Video(
      controller: video,
      fit: crop ? BoxFit.cover : BoxFit.contain,
      controls: null, // no overlay controls; timeline drives playback
    );
  }
}

PreviewPlayerController createDefaultPreviewPlayer() =>
    previewPlayerKind(isWindows: Platform.isWindows, isLinux: Platform.isLinux) ==
            PreviewPlayerKind.mediaKit
        ? MediaKitPreviewController()
        : VideoPlayerPreviewController();
