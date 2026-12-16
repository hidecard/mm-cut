/// Native voiceover recorder. Android: `mm_cut/native` channel
/// (AudioRecord 44.1kHz mono 16-bit WAV in MainActivity.kt).
/// Other native platforms: honest unavailable for now.
library;

import 'dart:io';

import 'package:flutter/services.dart';

import 'app_paths.dart';
import 'voice_recorder.dart';

class NativeVoiceRecorder implements VoiceRecorder {
  NativeVoiceRecorder();

  static const _channel = MethodChannel('mm_cut/native');
  bool _recording = false;

  @override
  bool get isAvailable => Platform.isAndroid;

  @override
  String get statusLabel => Platform.isAndroid
      ? 'Records from the microphone to a WAV voice track.'
      : 'Voiceover recording is Android-only in this build. '
            'Record with any app and use Import voice here.';

  @override
  bool get isRecording => _recording;

  @override
  Future<void> start() async {
    if (!isAvailable) throw StateError(statusLabel);
    final dir = appSupportDir ?? Directory.systemTemp.path;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await _channel.invokeMethod<void>('startVoiceRecording', {
      'path': '$dir/mm-cut-voiceover-$stamp.wav',
    });
    _recording = true;
  }

  @override
  Future<VoiceRecording?> stop() async {
    if (!_recording) return null;
    _recording = false;
    final result = await _channel.invokeMapMethod<String, Object?>(
      'stopVoiceRecording',
    );
    final path = result?['path'] as String?;
    final duration = (result?['durationSeconds'] as num?)?.toDouble() ?? 0;
    if (path == null || duration < 0.3) return null;
    return VoiceRecording(path: path, durationSeconds: duration);
  }

  @override
  Future<void> cancel() async {
    if (!_recording) return;
    _recording = false;
    try {
      await _channel.invokeMethod<void>('cancelVoiceRecording');
    } catch (_) {
      // Best effort; the temp WAV is overwritten next take.
    }
  }
}

VoiceRecorder createDefaultVoiceRecorder() => NativeVoiceRecorder();
