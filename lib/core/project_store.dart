/// Project file picking/saving abstraction (file_picker backed).
library;

import 'dart:typed_data';

/// A picked project file: display name + raw bytes.
class PickedProjectFile {
  const PickedProjectFile({required this.name, required this.bytes});
  final String name;
  final Uint8List bytes;
}

abstract class ProjectStore {
  /// Pick a `.mmcut.json` project file, or null when cancelled.
  Future<PickedProjectFile?> pickProject();

  /// Save [bytes] as a project file via the platform save dialog.
  /// Returns the saved path/name, or null when cancelled.
  Future<String?> saveProject(String suggestedName, Uint8List bytes);
}

/// Honest unavailable store (tests without injection / unsupported).
class UnavailableProjectStore implements ProjectStore {
  const UnavailableProjectStore();

  @override
  Future<PickedProjectFile?> pickProject() async {
    throw StateError('Project open is not available in this build.');
  }

  @override
  Future<String?> saveProject(String suggestedName, Uint8List bytes) async {
    throw StateError('Project save is not available in this build.');
  }
}
