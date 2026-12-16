/// Web projects library: session-only in memory (no durable
/// app-private storage wired); the home screen labels it honestly.
library;

import 'project_library.dart';

ProjectLibraryStore createDefaultProjectLibrary() =>
    SessionProjectLibraryStore();
