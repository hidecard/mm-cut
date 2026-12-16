/// Web beat analysis: no file/FFmpeg access in the browser build.
library;

import 'beat_detection.dart';

BeatAnalyzer createDefaultBeatAnalyzer() => const UnavailableBeatAnalyzer(
  'Beat detection needs the native app (web cannot read the '
  'music file). Markers saved in a project still show and snap.',
);
