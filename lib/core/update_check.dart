/// App auto-update check (v0.3.2): asks GitHub for the latest
/// Mm Cut release tag and, only when it is strictly newer than
/// [appVersion], surfaces a banner with the platform download
/// link. Offline / rate-limited / malformed responses fail
/// silently (null) — never a fake update, never a blocked launch.
/// The check can be disabled in settings; disabled means no
/// network request at all.
library;

import 'dart:convert';

/// Current app version. Keep in sync with pubspec + crates.
const appVersion = '0.4.0';

const updateRepo = 'hidecard/mm-cut';
const latestReleaseApiUrl =
    'https://api.github.com/repos/$updateRepo/releases/latest';
const latestReleasePageUrl = 'https://github.com/$updateRepo/releases/latest';

/// Parses `v0.3.2` / `0.3.2+53` into [0,3,2]; null if not semver-ish.
List<int>? parseVersion(String raw) {
  var s = raw.trim();
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  s = s.split('+').first.split('-').first;
  final parts = s.split('.');
  if (parts.isEmpty || parts.length > 3) return null;
  final out = <int>[];
  for (final p in parts) {
    final n = int.tryParse(p);
    if (n == null || n < 0) return null;
    out.add(n);
  }
  while (out.length < 3) {
    out.add(0);
  }
  return out;
}

/// True only when [candidate] is strictly newer than [current].
bool isNewerVersion(String candidate, String current) {
  final a = parseVersion(candidate);
  final b = parseVersion(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

class ReleaseAsset {
  const ReleaseAsset(this.name, this.url);
  final String name;
  final String url;
}

class UpdateInfo {
  const UpdateInfo({
    required this.tag,
    required this.pageUrl,
    required this.downloadUrl,
    required this.assetName,
  });

  /// e.g. `v0.3.3`.
  final String tag;
  final String pageUrl;

  /// Platform asset URL, or [pageUrl] when no asset matches.
  final String downloadUrl;

  /// Matched asset file name, null when falling back to the page.
  final String? assetName;

  String get version => tag.startsWith('v') ? tag.substring(1) : tag;
}

/// Picks the download asset for [platform]
/// (android|windows|macos|linux|web|ios). Null = use release page.
ReleaseAsset? pickPlatformAsset(List<ReleaseAsset> assets, String platform) {
  bool has(String needle) =>
      assets.any((a) => a.name.toLowerCase().contains(needle));
  ReleaseAsset? first(bool Function(String name) test) {
    for (final a in assets) {
      if (test(a.name.toLowerCase())) return a;
    }
    return null;
  }

  return switch (platform) {
    'android' => first((n) => n.endsWith('.apk')),
    'windows' =>
      first((n) => n.endsWith('setup.exe')) ??
          first((n) => n.contains('windows') && n.endsWith('.zip')),
    'macos' => first((n) => n.endsWith('.dmg')),
    'linux' =>
      first((n) => n.endsWith('.appimage')) ?? first((n) => n.endsWith('.deb')),
    'web' => first((n) => n.contains('web') && n.endsWith('.zip')),
    _ => has('') ? null : null, // iOS etc: release page only.
  };
}

/// Parses a GitHub `releases/latest` JSON body. Returns null when
/// the tag is not newer than [current] or the body is unusable.
/// Drafts/prereleases never count (the API's latest already
/// excludes them, but be explicit).
UpdateInfo? updateFromReleaseJson(
  String body, {
  String current = appVersion,
  String platform = 'android',
}) {
  try {
    final json = jsonDecode(body);
    if (json is! Map) return null;
    if (json['draft'] == true || json['prerelease'] == true) return null;
    final tag = json['tag_name'];
    if (tag is! String || !isNewerVersion(tag, current)) return null;
    final pageUrl = json['html_url'] is String
        ? json['html_url'] as String
        : latestReleasePageUrl;
    final assets = <ReleaseAsset>[];
    final rawAssets = json['assets'];
    if (rawAssets is List) {
      for (final a in rawAssets) {
        if (a is Map &&
            a['name'] is String &&
            a['browser_download_url'] is String) {
          assets.add(
            ReleaseAsset(
              a['name'] as String,
              a['browser_download_url'] as String,
            ),
          );
        }
      }
    }
    final picked = pickPlatformAsset(assets, platform);
    return UpdateInfo(
      tag: tag,
      pageUrl: pageUrl,
      downloadUrl: picked?.url ?? pageUrl,
      assetName: picked?.name,
    );
  } catch (_) {
    return null; // malformed body: fail silent
  }
}

/// Fetches the latest-release JSON body; null on any failure.
abstract class UpdateFetcher {
  Future<String?> fetchLatestReleaseJson();
}

/// Whether the update check is enabled (default on).
abstract class UpdateSettingsStore {
  Future<bool> isEnabled();
  Future<void> setEnabled(bool enabled);
}

class InMemoryUpdateSettingsStore implements UpdateSettingsStore {
  InMemoryUpdateSettingsStore({bool enabled = true}) : _enabled = enabled;
  bool _enabled;

  @override
  Future<bool> isEnabled() async => _enabled;

  @override
  Future<void> setEnabled(bool enabled) async => _enabled = enabled;
}

class UpdateChecker {
  const UpdateChecker({
    required this.fetcher,
    required this.settings,
    this.current = appVersion,
    this.platform = 'android',
  });

  final UpdateFetcher fetcher;
  final UpdateSettingsStore settings;
  final String current;
  final String platform;

  /// Null = up to date, disabled, offline, or unusable response.
  /// Never throws.
  Future<UpdateInfo?> check() async {
    try {
      if (!await settings.isEnabled()) return null;
      final body = await fetcher.fetchLatestReleaseJson();
      if (body == null) return null;
      return updateFromReleaseJson(body, current: current, platform: platform);
    } catch (_) {
      return null; // offline-safe: fail silent
    }
  }
}
