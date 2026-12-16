library;

import 'dart:io';

import 'app_paths.dart';
import 'onboarding.dart';

class FileOnboardingStore implements OnboardingStore {
  FileOnboardingStore({String? dirPath}) : _dirPath = dirPath;
  final String? _dirPath;

  File get _file {
    final dir =
        _dirPath ??
        appSupportDir ??
        (Platform.environment['HOME'] != null
            ? '${Platform.environment['HOME']}/.mm-cut'
            : '${Directory.systemTemp.path}/mm-cut');
    return File('$dir/help-seen.txt');
  }

  @override
  Future<bool> hasSeenHelp() async {
    try {
      return await _file.exists();
    } catch (_) {
      return true; // never block launch on the help flag
    }
  }

  @override
  Future<void> markHelpSeen() async {
    try {
      await _file.parent.create(recursive: true);
      await _file.writeAsString('seen');
    } catch (_) {}
  }
}

OnboardingStore createDefaultOnboardingStore() => FileOnboardingStore();
