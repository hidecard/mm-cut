library;

import 'dart:io';

import 'music_library.dart';

/// Generates [loop] into `<temp>/mm-cut-music/` on first use and
/// reuses the cached file afterwards (rendering is deterministic,
/// so a size match means the same audio).
Future<String?> writeBundledLoop(BundledLoop loop) async {
  final dir = Directory('${Directory.systemTemp.path}/mm-cut-music');
  await dir.create(recursive: true);
  final file = File('${dir.path}/${loop.fileName}');
  final bytes = renderLoopWav(loop);
  if (await file.exists() && await file.length() == bytes.length) {
    return file.path;
  }
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
