/// Native project store: file_picker + real file write on desktop
/// (save dialogs there return a path without writing bytes).
library;

import 'dart:io';
import 'dart:typed_data';

import 'file_picker_project_store.dart';
import 'project_store.dart';

Future<void> _writeBytes(String path, Uint8List bytes) =>
    File(path).writeAsBytes(bytes, flush: true);

ProjectStore createDefaultProjectStore() =>
    const FilePickerProjectStore(writeBytesToPath: _writeBytes);
