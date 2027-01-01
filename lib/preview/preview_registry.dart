import 'package:flutter/widgets.dart';

import '../core/models.dart';
import '../core/project_file.dart';
import '../core/project_library.dart';
import '../ui/diagnostics_screen.dart';
import '../ui/editor_screen.dart';
import '../ui/home_screen.dart';

/// FlutterPeek manual registry for Mm Cut (M1a).
///
/// Screens are registered by hand with sample data. No auto-detect.
/// Native features (export, models, file picking) are not wired here:
/// the preview is for daily UI work, final testing stays on a phone.
class PreviewEntry {
  const PreviewEntry(this.name, this.builder);
  final String name;
  final WidgetBuilder builder;
}

MmCutProject _sampleProject() => MmCutProject(
  clips: [
    Clip(id: 'c1', name: 'Intro', sourcePath: 'demo://intro', sourceDuration: 12),
    Clip(id: 'c2', name: 'Main', sourcePath: 'demo://main', sourceDuration: 20),
  ],
  cues: [CaptionCue(id: 'q1', start: 0, end: 3, text: 'မင်္ဂလာပါ')],
);

ProjectEntry _entry(String id, String name, int updated) => ProjectEntry(
  id: id,
  name: name,
  updatedAtMs: updated,
  projectJson: _sampleProject().encode(),
);

Widget _home(BuildContext context) => HomeScreen(
  library: InMemoryProjectLibraryStore([
    _entry('p1', 'My Vlog', 200),
    _entry('p2', 'Product clip', 100),
  ]),
);

Widget _homeEmpty(BuildContext context) =>
    HomeScreen(library: InMemoryProjectLibraryStore());

Widget _editor(BuildContext context) => const EditorScreen();

Widget _diagnostics(BuildContext context) => const DiagnosticsScreen();

const previewRegistry = <PreviewEntry>[
  PreviewEntry('Home (sample projects)', _home),
  PreviewEntry('Home (empty)', _homeEmpty),
  PreviewEntry('Editor', _editor),
  PreviewEntry('Diagnostics', _diagnostics),
];
