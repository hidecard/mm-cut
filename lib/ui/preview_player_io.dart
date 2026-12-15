import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'preview_player.dart';

/// Native decoded playback via the platform decoder
/// (`video_player`: ExoPlayer on Android, AVFoundation on
/// iOS/macOS). Windows/Linux compile this file but have no
/// registered implementation, so [open] throws
/// MissingPluginException and the editor falls back to the
/// thumbnail preview with that reason shown.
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

PreviewPlayerController createDefaultPreviewPlayer() =>
    VideoPlayerPreviewController();
