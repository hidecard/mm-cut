/// Platform projects library: real files on native, session-only
/// on web.
library;

export 'project_library_stub.dart'
    if (dart.library.io) 'project_library_io.dart';
