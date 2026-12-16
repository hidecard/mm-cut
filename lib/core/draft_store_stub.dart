/// Web draft store: no durable app-private file storage is wired,
/// so autosave is honestly unavailable (project save/load via
/// file picker still works).
library;

import 'draft_store.dart';

DraftStore createDefaultDraftStore() => const UnavailableDraftStore();
