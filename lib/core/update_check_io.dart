/// Native update check: one HTTPS GET to the GitHub releases API
/// (6s timeout, fail silent) + a marker-file setting.
library;

import 'dart:convert';
import 'dart:io';

import 'app_paths.dart';
import 'update_check.dart';

String get updatePlatform {
  if (Platform.isAndroid) return 'android';
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isLinux) return 'linux';
  if (Platform.isIOS) return 'ios';
  return 'web';
}

class HttpUpdateFetcher implements UpdateFetcher {
  HttpUpdateFetcher({HttpClient? client}) : _client = client;
  final HttpClient? _client;

  @override
  Future<String?> fetchLatestReleaseJson() async {
    final client = _client ?? HttpClient();
    try {
      final request = await client
          .getUrl(Uri.parse(latestReleaseApiUrl))
          .timeout(const Duration(seconds: 6));
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      request.headers.set(HttpHeaders.userAgentHeader, 'MmCut/$appVersion');
      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        return null; // offline / rate-limited: fail silent
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      return null;
    } finally {
      if (_client == null) client.close(force: true);
    }
  }
}

class FileUpdateSettingsStore implements UpdateSettingsStore {
  FileUpdateSettingsStore({String? dirPath}) : _dirPath = dirPath;
  final String? _dirPath;

  File get _file {
    final dir =
        _dirPath ??
        appSupportDir ??
        (Platform.environment['HOME'] != null
            ? '${Platform.environment['HOME']}/.mm-cut'
            : '${Directory.systemTemp.path}/mm-cut');
    return File('$dir/update-check-off.txt');
  }

  @override
  Future<bool> isEnabled() async {
    try {
      return !await _file.exists();
    } catch (_) {
      return true;
    }
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    try {
      if (enabled) {
        if (await _file.exists()) await _file.delete();
      } else {
        await _file.parent.create(recursive: true);
        await _file.writeAsString('off');
      }
    } catch (_) {}
  }
}

UpdateChecker createDefaultUpdateChecker() => UpdateChecker(
  fetcher: HttpUpdateFetcher(),
  settings: FileUpdateSettingsStore(),
  platform: updatePlatform,
);
