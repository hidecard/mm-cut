/// Web voiceover: no microphone recorder in the browser build.
library;

import 'voice_recorder.dart';

VoiceRecorder createDefaultVoiceRecorder() =>
    const UnavailableVoiceRecorder(
      'Voiceover recording needs the Android app. '
      'Use Import voice in the browser build.',
    );
