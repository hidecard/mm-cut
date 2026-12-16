/// Platform diagnostics runner: real probes on native, honest
/// web report in the browser.
library;

export 'diagnostics_stub.dart' if (dart.library.io) 'diagnostics_io.dart';
