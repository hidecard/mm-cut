/// Real project open/save via file_picker (pinned in pubspec).
///
/// Save: bytes are passed to the dialog (Android/iOS/web write them;
/// desktop returns a path only, so [writeBytesToPath] writes there —
/// writing the same bytes again on mobile is harmless when a real
/// path comes back).
library;

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'project_store.dart';

class FilePickerProjectStore implements ProjectStore {
  const FilePickerProjectStore({required this.writeBytesToPath});

  final Future<void> Function(String path, Uint8List bytes)? writeBytesToPath;

  @override
  Future<PickedProjectFile?> pickProject() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Open Mm Cut project',
      type: FileType.custom,
      allowedExtensions: const ['json'],
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null) {
      throw StateError('Could not read ${file.name}.');
    }
    return PickedProjectFile(name: file.name, bytes: bytes);
  }

  @override
  Future<String?> saveProject(String suggestedName, Uint8List bytes) async {
    final path = await FilePicker.saveFile(
      dialogTitle: 'Save Mm Cut project',
      fileName: suggestedName,
      type: FileType.custom,
      allowedExtensions: const ['json'],
      bytes: bytes,
    );
    if (path == null) return null;
    final write = writeBytesToPath;
    if (write != null) await write(path, bytes);
    return path;
  }
}
