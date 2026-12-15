/// Photo-clip preview bytes: real file read on native, honest
/// unavailable (null) on web.
library;

export 'image_bytes_stub.dart' if (dart.library.io) 'image_bytes_io.dart';
