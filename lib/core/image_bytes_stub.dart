/// Web: no dart:io file access, so photo preview bytes are
/// unavailable and the preview shows its honest placeholder.
library;

import 'dart:typed_data';

Future<Uint8List?> readImageBytes(String path) async => null;
