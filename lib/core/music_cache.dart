/// Cache writer for bundled procedural music loops. Native writes
/// the generated WAV under the system temp cache; web returns null
/// (export execution is unavailable there anyway) and the UI says
/// so instead of pretending a track was added.
library;

export 'music_cache_stub.dart' if (dart.library.io) 'music_cache_io.dart';
