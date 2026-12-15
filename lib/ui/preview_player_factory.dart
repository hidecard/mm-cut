/// Platform preview player: real platform decoder on native
/// (Android/iOS/macOS; Windows/Linux throw on open and fall back),
/// honest unavailable on web.
library;

export 'preview_player_stub.dart' if (dart.library.io) 'preview_player_io.dart';
