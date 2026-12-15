/// Platform model manager: real HTTPS download + on-disk cache on
/// native, honest unavailable downloader + in-memory cache on web.
library;

export 'model_manager_stub.dart'
    if (dart.library.io) 'model_manager_io_factory.dart';
