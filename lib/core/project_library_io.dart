/// Native projects library: one JSON file per project under
/// `<appSupport>/projects/`, atomic tmp+rename writes. The legacy
/// single autosave draft (`draft.mmcut.json`, v0.1.35) migrates
/// into the library as "Restored draft" on first load and the
/// legacy file is removed so it cannot migrate twice.
library;

import 'dart:io';

import 'app_paths.dart';
import 'project_library.dart';

class FileProjectLibraryStore implements ProjectLibraryStore {
  FileProjectLibraryStore({String? dirPath}) : _dirPath = dirPath;

  final String? _dirPath;

  String get _baseDir {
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

  Directory get _dir => Directory('$_baseDir/projects');
  File _fileFor(String id) => File(
    '${_dir.path}/${id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.json',
  );
  File get _legacyDraft => File('$_baseDir/draft.mmcut.json');

  @override
  bool get isAvailable => true;

  @override
  Future<List<ProjectEntry>> listProjects() async {
    final entries = <ProjectEntry>[];
    try {
      if (await _dir.exists()) {
        await for (final entity in _dir.list()) {
          if (entity is! File || !entity.path.endsWith('.json')) continue;
          try {
            entries.add(ProjectEntry.decode(await entity.readAsString()));
          } catch (_) {
            // Corrupt entry file: skip it, never crash the home list.
          }
        }
      }
    } catch (_) {
      // Unreadable library dir: start empty rather than crash.
    }
    if (entries.isEmpty) {
      final migrated = await _migrateLegacyDraft();
      if (migrated != null) entries.add(migrated);
    }
    entries.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return entries;
  }

  Future<ProjectEntry?> _migrateLegacyDraft() async {
    try {
      if (!await _legacyDraft.exists()) return null;
      final text = await _legacyDraft.readAsString();
      if (text.trim().isEmpty) return null;
      final entry = ProjectEntry(
        id: 'draft-migrated',
        name: 'Restored draft · မူကြမ်း',
        updatedAtMs:
            (await _legacyDraft.stat()).modified.millisecondsSinceEpoch,
        projectJson: text,
      );
      // Validate before keeping: a corrupt draft is dropped, and
      // the legacy file removed either way (migration runs once).
      entry.project;
      await saveProject(entry);
      await _legacyDraft.delete();
      return entry;
    } catch (_) {
      try {
        if (await _legacyDraft.exists()) await _legacyDraft.delete();
      } catch (_) {}
      return null;
    }
  }

  @override
  Future<void> saveProject(ProjectEntry entry) async {
    await _dir.create(recursive: true);
    final file = _fileFor(entry.id);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(entry.encode(), flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> deleteProject(String id) async {
    try {
      final file = _fileFor(id);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Already gone / locked: deleting is best-effort.
    }
  }
}

ProjectLibraryStore createDefaultProjectLibrary() => FileProjectLibraryStore();
