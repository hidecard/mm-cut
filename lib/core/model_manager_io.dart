/// Native (dart:io) implementations of the model manager boundaries.
///
/// Not imported by the web build. The app entry point wires these in on
/// Android/Windows/macOS/Linux once the app-support directory is known;
/// until then the UI uses the honest unavailable/in-memory defaults.
library;

import 'dart:io';
import 'dart:typed_data';

import 'model_manager.dart';

/// Downloads model files over HTTPS. This is a one-time file download,
/// not an inference API: after install the model runs fully offline.
class HttpModelDownloader implements ModelDownloader {
  HttpModelDownloader({HttpClient? client}) : _client = client;

  final HttpClient? _client;

  @override
  Stream<List<int>> download(Uri url) async* {
    if (url.scheme != 'https') {
      throw StateError('Model downloads must use HTTPS (got: $url).');
    }
    final client = _client ?? HttpClient();
    try {
      final request = await client.getUrl(url);
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw StateError(
          'Model download failed: HTTP ${response.statusCode} for $url',
        );
      }
      yield* response;
    } finally {
      if (_client == null) client.close(force: true);
    }
  }
}

/// Model cache on disk: `<rootDir>/models/<id>/<fileName>`.
class FileModelStorage implements ModelStorage {
  FileModelStorage(this.rootDir);

  /// App-support directory (per platform), supplied by the entry point.
  final String rootDir;

  File _file(String cachePath) =>
      File('$rootDir${Platform.pathSeparator}$cachePath');

  @override
  String? absolutePath(String cachePath) => _file(cachePath).absolute.path;

  @override
  Future<bool> exists(String cachePath) => _file(cachePath).exists();

  @override
  Future<void> write(String cachePath, List<int> bytes) async {
    final file = _file(cachePath);
    await file.parent.create(recursive: true);
    // Write to a temp file first so a crash mid-write never leaves a
    // partial model that looks installed.
    final tmp = File('${file.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<Uint8List?> read(String cachePath) async {
    final file = _file(cachePath);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> delete(String cachePath) async {
    final file = _file(cachePath);
    if (await file.exists()) await file.delete();
  }
}
