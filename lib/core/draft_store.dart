/// Autosave draft storage: the editor writes the current project
/// JSON here (debounced) so closing the app never loses work, and
/// restores it on next launch. Media stays referenced by path.
library;

abstract class DraftStore {
  /// Saved draft project JSON, or null when there is no draft.
  Future<String?> loadDraft();

  Future<void> saveDraft(String projectJson);

  Future<void> clearDraft();
}

/// No-op store (web, tests without injection): autosave honestly
/// does nothing instead of pretending a draft was kept.
class UnavailableDraftStore implements DraftStore {
  const UnavailableDraftStore();

  @override
  Future<String?> loadDraft() async => null;

  @override
  Future<void> saveDraft(String projectJson) async {}

  @override
  Future<void> clearDraft() async {}
}
