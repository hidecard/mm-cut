/// Web model manager: browsers get no model downloads in the preview
/// build; the panel says so honestly instead of faking an install.
library;

import 'model_manager.dart';

LocalModelManager createDefaultModelManager({
  void Function(String modelId)? onStateChanged,
}) {
  return LocalModelManager(
    downloader: const UnavailableModelDownloader(),
    storage: InMemoryModelStorage(),
    onStateChanged: onStateChanged,
  );
}
