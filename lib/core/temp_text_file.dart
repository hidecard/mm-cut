/// Writes a small text file (caption SRT for burn-in) to a temp path
/// FFmpeg can read. Null on web — export execution is unavailable
/// there anyway, and the UI says so instead of faking burn-in.
library;

export 'temp_text_file_stub.dart' if (dart.library.io) 'temp_text_file_io.dart';
