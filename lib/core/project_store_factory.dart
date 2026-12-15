/// Platform project store: file_picker everywhere; desktop save
/// dialogs return a path only, so native builds write the bytes.
library;

export 'project_store_stub.dart'
    if (dart.library.io) 'project_store_io_factory.dart';
