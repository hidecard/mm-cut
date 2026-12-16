/// Platform beat analyzer.
library;

export 'beat_detection_stub.dart'
    if (dart.library.io) 'beat_detection_io.dart';
