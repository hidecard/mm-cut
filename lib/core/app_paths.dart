/// Absolute app directories supplied by the platform entry point
/// (Android filesDir/externalFilesDir via method channel). Relative
/// paths break on Android: process cwd is not writable, so export
/// and model lookup must use absolute paths.
library;

String? appSupportDir;
String? appExportDir;

void setAppDirs({String? supportDir, String? exportDir}) {
  appSupportDir = supportDir;
  appExportDir = exportDir;
}
