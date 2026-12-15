/// Real media picking via file_picker (pinned in pubspec).
///
/// Native: returns a real file path, bytes are NOT loaded (videos are
/// large). Web: there is no path, so bytes are loaded for the probe and
/// [MediaSource.path] carries the blob URL file_picker provides.
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'media_import.dart';

class FilePickerMediaPicker extends MediaPicker {
  const FilePickerMediaPicker();

  @override
  Future<MediaSource?> pickVideo() =>
      _pick('Import video — Mm Cut', FileType.video);

  @override
  Future<MediaSource?> pickPhoto() =>
      _pick('Import photo — Mm Cut', FileType.image);

  @override
  Future<MediaSource?> pickAudio() =>
      _pick('Import music — Mm Cut', FileType.audio);

  Future<MediaSource?> _pick(String title, FileType type) async {
    final result = await FilePicker.pickFiles(
      dialogTitle: title,
      type: type,
      allowMultiple: false,
      withData: kIsWeb,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.single;
    final path = file.path;
    if (path == null && file.bytes == null) return null;
    return MediaSource(
      path: path ?? 'web://${file.name}',
      name: file.name,
      sizeBytes: file.size,
      bytes: file.bytes,
    );
  }
}
