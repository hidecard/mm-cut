/// Platform sidecar runners: real process-backed runners when the
/// binary is located on native, honest unavailable on web (browsers
/// cannot run local processes).
library;

export 'sidecar_stub.dart' if (dart.library.io) 'sidecar_io_factory.dart';
