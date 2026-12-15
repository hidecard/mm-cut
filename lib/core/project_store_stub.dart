/// Web project store: file_picker downloads/uploads the bytes.
library;

import 'file_picker_project_store.dart';
import 'project_store.dart';

ProjectStore createDefaultProjectStore() =>
    const FilePickerProjectStore(writeBytesToPath: null);
