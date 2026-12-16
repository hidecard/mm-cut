/// Projects library: multiple named drafts on the home screen.
///
/// Each entry wraps the same `.mmcut.json` project JSON the editor
/// autosaves, plus display metadata (name, updated time, clip
/// count, duration, first-clip thumbnail source) so the home list
/// never has to decode every timeline just to render.
library;

import 'dart:convert';

import 'models.dart';
import 'project_file.dart';

class ProjectEntry {
  ProjectEntry({
    required this.id,
    required this.name,
    required this.updatedAtMs,
    required this.projectJson,
  });

  final String id;
  String name;
  int updatedAtMs;

  /// Encoded [MmCutProject] JSON (media referenced by path).
  String projectJson;

  MmCutProject get project => MmCutProject.decode(projectJson);

  // Metadata is derived from the project JSON on demand; decoding
  // is cheap next to rendering and keeps one source of truth.
  ({int clips, double seconds, AspectPreset aspect, Clip? first}) get _meta {
    try {
      final p = project;
      return (
        clips: p.clips.length,
        seconds: p.clips.fold(0.0, (sum, c) => sum + c.duration),
        aspect: p.aspect,
        first: p.clips.isEmpty ? null : p.clips.first,
      );
    } catch (_) {
      return (clips: 0, seconds: 0, aspect: AspectPreset.vertical, first: null);
    }
  }

  int get clipCount => _meta.clips;
  double get durationSeconds => _meta.seconds;
  AspectPreset get aspect => _meta.aspect;
  Clip? get firstClip => _meta.first;

  String encode() => jsonEncode({
    'app': 'mm-cut-project-entry',
    'version': 1,
    'id': id,
    'name': name,
    'updatedAtMs': updatedAtMs,
    'project': jsonDecode(projectJson),
  });

  static ProjectEntry decode(String text) {
    final map = jsonDecode(text) as Map<String, Object?>;
    if (map['app'] != 'mm-cut-project-entry') {
      throw const FormatException('Not an Mm Cut project entry');
    }
    return ProjectEntry(
      id: map['id'] as String,
      name: (map['name'] as String?)?.trim().isNotEmpty == true
          ? map['name'] as String
          : 'Untitled project',
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
      projectJson: jsonEncode(map['project']),
    );
  }

  ProjectEntry copy() => ProjectEntry(
    id: id,
    name: name,
    updatedAtMs: updatedAtMs,
    projectJson: projectJson,
  );
}

/// A fresh empty project (no demo clips — CapCut-style blank
/// timeline the user imports into).
MmCutProject blankProject() => MmCutProject(clips: [], cues: []);

String newProjectId(DateTime now) =>
    'p${now.millisecondsSinceEpoch.toRadixString(36)}';

abstract class ProjectLibraryStore {
  /// All entries, newest first. Migrates a legacy single autosave
  /// draft into the library on first load (native store).
  Future<List<ProjectEntry>> listProjects();

  Future<void> saveProject(ProjectEntry entry);

  Future<void> deleteProject(String id);

  /// False on web: the home screen says so honestly instead of
  /// pretending projects persist.
  bool get isAvailable;
}

/// In-memory library (tests, and web session-only use).
class InMemoryProjectLibraryStore implements ProjectLibraryStore {
  InMemoryProjectLibraryStore([List<ProjectEntry>? seed])
    : _entries = {for (final e in seed ?? const <ProjectEntry>[]) e.id: e};

  final Map<String, ProjectEntry> _entries;

  @override
  bool get isAvailable => true;

  @override
  Future<List<ProjectEntry>> listProjects() async {
    final list = [for (final e in _entries.values) e.copy()]
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return list;
  }

  @override
  Future<void> saveProject(ProjectEntry entry) async {
    _entries[entry.id] = entry.copy();
  }

  @override
  Future<void> deleteProject(String id) async {
    _entries.remove(id);
  }
}

/// Web: no durable app-private storage wired, so projects are
/// session-only in memory and the UI labels that honestly.
class SessionProjectLibraryStore extends InMemoryProjectLibraryStore {
  @override
  bool get isAvailable => false;
}
