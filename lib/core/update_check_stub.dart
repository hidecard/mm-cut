/// Web: no dart:io HTTP here, so the check honestly does nothing
/// (the web build is served fresh anyway).
library;

import 'update_check.dart';

class _NoopFetcher implements UpdateFetcher {
  const _NoopFetcher();
  @override
  Future<String?> fetchLatestReleaseJson() async => null;
}

UpdateChecker createDefaultUpdateChecker() => UpdateChecker(
  fetcher: const _NoopFetcher(),
  settings: InMemoryUpdateSettingsStore(),
  platform: 'web',
);
