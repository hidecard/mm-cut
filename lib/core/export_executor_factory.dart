/// Platform export executor: real FFmpeg process on native, honest
/// unavailable on web (browsers cannot run local processes).
library;

export 'export_executor_stub.dart'
    if (dart.library.io) 'export_executor_io_factory.dart';
