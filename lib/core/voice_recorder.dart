/// Voiceover recording: microphone → WAV file → voice track at
/// the playhead. Android records natively (AudioRecord via the
/// `mm_cut/native` channel, RECORD_AUDIO runtime permission);
/// desktop/web have no recorder in this build and say so honestly
/// — Import voice remains available everywhere.
library;

class VoiceRecording {
  const VoiceRecording({required this.path, required this.durationSeconds});
  final String path;
  final double durationSeconds;
}

abstract class VoiceRecorder {
  /// True when [start] can work on this platform.
  bool get isAvailable;

  /// Honest reason when unavailable (shown in the UI).
  String get statusLabel;

  bool get isRecording;

  /// Start recording to a new WAV in the app files dir.
  /// Throws with the platform reason (e.g. permission denied).
  Future<void> start();

  /// Stop and return the finished WAV, or null when nothing
  /// usable was recorded (too short / cancelled).
  Future<VoiceRecording?> stop();

  /// Discard the current recording.
  Future<void> cancel();
}

class UnavailableVoiceRecorder implements VoiceRecorder {
  const UnavailableVoiceRecorder(this.statusLabel);
  @override
  final String statusLabel;
  @override
  bool get isAvailable => false;
  @override
  bool get isRecording => false;
  @override
  Future<void> start() async => throw StateError(statusLabel);
  @override
  Future<VoiceRecording?> stop() async => null;
  @override
  Future<void> cancel() async {}
}
