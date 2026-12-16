/// Native draft store: one JSON file in the app support dir
/// (Android filesDir via app_paths), or a per-user data dir on
/// desktop. Writes are atomic (tmp file + rename) so a crash
/// mid-save cannot corrupt the previous draft.
library;

import 'dart:io';

import 'app_paths.dart';
import 'draft_store.dart';

class FileDraftStore implements DraftStore {
  FileDraftStore({String? dirPath}) : _dirPath = dirPath;

  final String? _dirPath;

  String get _dir {
    if (_dirPath != null) return _dirPath;
    if (appSupportDir != null) return appSupportDir!;
    final env = Platform.environment;
    if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null && appData.isNotEmpty) return '$appData\\MmCut';
    } else {
      final home = env['HOME'];
      if (home != null && home.isNotEmpty) return '$home/.mm-cut';
    }
    return '${Directory.systemTemp.path}/mm-cut';
  }

  File get _file => File('$_dir/draft.mmcut.json');

  @override
  Future<String?> loadDraft() async {
    try {
      if (!await _file.exists()) return null;
      final text = await _file.readAsString();
      return text.trim().isEmpty ? null : text;
    } catch (_) {
      return null; // unreadable draft: start fresh, never crash
    }
  }

  @override
  Future<void> saveDraft(String projectJson) async {
    await Directory(_dir).create(recursive: true);
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(projectJson, flush: true);
    await tmp.rename(_file.path);
  }

  @override
  Future<void> clearDraft() async {
    try {
      if (await _file.exists()) await _file.delete();
    } catch (_) {
      // Already gone / locked: clearing is best-effort.
    }
  }
}

DraftStore createDefaultDraftStore() => FileDraftStore();
