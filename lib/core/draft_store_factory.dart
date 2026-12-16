/// Platform draft store: real file on native, unavailable on web.
library;

export 'draft_store_stub.dart' if (dart.library.io) 'draft_store_io.dart';
