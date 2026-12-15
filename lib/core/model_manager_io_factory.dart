/// Native model manager factory (dart:io platforms): real HTTPS
/// one-time download, SHA-256 verify, on-disk cache.
library;

import 'dart:io';

import 'app_paths.dart';
import 'model_manager.dart';
import 'model_manager_io.dart';

LocalModelManager createDefaultModelManager({
  void Function(String modelId)? onStateChanged,
}) {
  // Cache root: system temp for now; move to the per-platform
  // app-support directory when path_provider is wired (docs/ai-models.md).
  final root = appSupportDir != null
      ? '$appSupportDir/mm-cut'
      : '${Directory.systemTemp.path}/mm-cut';
  return LocalModelManager(
    downloader: HttpModelDownloader(),
    storage: FileModelStorage(root),
    onStateChanged: onStateChanged,
  );
}
