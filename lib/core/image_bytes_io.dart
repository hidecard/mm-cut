/// Native: read a photo clip's real file bytes for preview.
/// Returns null on any failure (missing file, demo URI) — the
/// preview then shows its honest placeholder, never a fake image.
library;

import 'dart:io';
import 'dart:typed_data';

Future<Uint8List?> readImageBytes(String path) async {
  if (path.startsWith('demo://')) return null;
  try {
    final bytes = await File(path).readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}
