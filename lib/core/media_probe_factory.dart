/// Platform media probe: seeking file probe on native, bytes probe on web.
library;

export 'media_probe_stub.dart' if (dart.library.io) 'media_probe_io.dart';
