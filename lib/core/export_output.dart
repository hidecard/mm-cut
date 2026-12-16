/// What happens after export finishes: save to the phone gallery
/// (Android MediaStore, Movies/Mm Cut), share via the system
/// share sheet, or open the containing folder on desktop.
library;

abstract class ExportOutputService {
  /// True when [saveToGallery] can work (Android).
  bool get canSaveToGallery;

  /// Copy [path] into the gallery. Returns a human-readable
  /// location (e.g. `Movies/Mm Cut/mm-cut-….mp4`), or null when
  /// unsupported. Throws with the platform error on failure.
  Future<String?> saveToGallery(String path);

  /// Open the system share sheet for [path]. False when sharing
  /// is not available on this platform.
  Future<bool> shareFile(String path);

  /// Open the folder containing [path] (desktop). False when not
  /// available.
  Future<bool> openContainingFolder(String path);
}

/// Honest unavailable service (web / tests without injection).
class UnavailableExportOutput implements ExportOutputService {
  const UnavailableExportOutput();

  @override
  bool get canSaveToGallery => false;

  @override
  Future<String?> saveToGallery(String path) async => null;

  @override
  Future<bool> shareFile(String path) async => false;

  @override
  Future<bool> openContainingFolder(String path) async => false;
}
