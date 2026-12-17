import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_library.dart';
import 'package:mm_cut/core/sha256.dart';
import 'package:mm_cut/core/update_check.dart';
import 'package:mm_cut/ui/home_screen.dart';
import 'package:mm_cut/ui/theme.dart';

String releaseJson(String tag, {bool prerelease = false}) => jsonEncode({
  'tag_name': tag,
  'html_url': 'https://github.com/hidecard/mm-cut/releases/tag/$tag',
  'draft': false,
  'prerelease': prerelease,
  'assets': [
    {
      'name': 'mm-cut-android-$tag.apk',
      'browser_download_url': 'https://example.com/app.apk',
    },
    {
      'name': 'mm-cut-windows-$tag-setup.exe',
      'browser_download_url': 'https://example.com/setup.exe',
    },
    {
      'name': 'mm-cut-linux-$tag-x86_64.AppImage',
      'browser_download_url': 'https://example.com/app.AppImage',
    },
  ],
});

class FakeFetcher implements UpdateFetcher {
  FakeFetcher(this.body, {this.throws = false});
  final String? body;
  final bool throws;
  int calls = 0;
  @override
  Future<String?> fetchLatestReleaseJson() async {
    calls++;
    if (throws) throw Exception('offline');
    return body;
  }
}

void main() {
  group('version compare', () {
    test('newer only, strictly', () {
      expect(isNewerVersion('v0.3.3', '0.3.2'), isTrue);
      expect(isNewerVersion('v0.4.0', '0.3.9'), isTrue);
      expect(isNewerVersion('v1.0.0', '0.9.9'), isTrue);
      expect(isNewerVersion('v0.3.2', '0.3.2'), isFalse);
      expect(isNewerVersion('v0.3.1', '0.3.2'), isFalse);
      expect(isNewerVersion('models-v1', '0.3.2'), isFalse);
      expect(isNewerVersion('garbage', '0.3.2'), isFalse);
    });
  });

  group('release json', () {
    test('newer tag picks platform asset', () {
      final info = updateFromReleaseJson(
        releaseJson('v9.9.9'),
        platform: 'android',
      );
      expect(info?.tag, 'v9.9.9');
      expect(info?.downloadUrl, 'https://example.com/app.apk');
      expect(info?.assetName, contains('.apk'));
      final win = updateFromReleaseJson(
        releaseJson('v9.9.9'),
        platform: 'windows',
      );
      expect(win?.downloadUrl, endsWith('setup.exe'));
      final ios = updateFromReleaseJson(
        releaseJson('v9.9.9'),
        platform: 'ios',
      );
      expect(ios?.assetName, isNull);
      expect(ios?.downloadUrl, contains('/releases/tag/'));
    });

    test('same/older/prerelease/malformed = no update', () {
      expect(updateFromReleaseJson(releaseJson('v$appVersion')), isNull);
      expect(updateFromReleaseJson(releaseJson('v0.0.1')), isNull);
      expect(
        updateFromReleaseJson(releaseJson('v9.9.9', prerelease: true)),
        isNull,
      );
      expect(updateFromReleaseJson('not json'), isNull);
      expect(updateFromReleaseJson('{}'), isNull);
    });
  });

  group('checker fail-silent', () {
    test('offline throw and null body return null', () async {
      final a = UpdateChecker(
        fetcher: FakeFetcher(null, throws: true),
        settings: InMemoryUpdateSettingsStore(),
      );
      expect(await a.check(), isNull);
      final b = UpdateChecker(
        fetcher: FakeFetcher(null),
        settings: InMemoryUpdateSettingsStore(),
      );
      expect(await b.check(), isNull);
    });

    test('disabled setting makes no request', () async {
      final fetcher = FakeFetcher(releaseJson('v9.9.9'));
      final checker = UpdateChecker(
        fetcher: fetcher,
        settings: InMemoryUpdateSettingsStore(enabled: false),
      );
      expect(await checker.check(), isNull);
      expect(fetcher.calls, 0);
    });
  });

  group('model update check', () {
    test('stale hash flagged, matching and missing not', () async {
      final good = [1, 2, 3];
      ModelSpec spec(String id, List<int> bytes) => ModelSpec(
        id: id,
        job: AiJobKind.autoCaption,
        displayName: id,
        fileName: '$id.bin',
        approxSizeMb: 1,
        license: 'MIT',
        commercialUseAllowed: true,
        downloadUrl: 'https://example.com/$id.bin',
        sha256: sha256Hex(bytes),
        sizeBytes: bytes.length,
      );
      final storage = InMemoryModelStorage();
      final manager = LocalModelManager(
        downloader: const UnavailableModelDownloader(),
        storage: storage,
        catalog: [spec('good', good), spec('stale', good), spec('missing', good)],
      );
      await storage.write('models/good/good.bin', good);
      await storage.write('models/stale/stale.bin', [9, 9, 9]);
      expect(await manager.modelsNeedingUpdate(), ['stale']);
    });
  });

  testWidgets('home shows update banner + toggle, dismiss hides', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final checker = UpdateChecker(
      fetcher: FakeFetcher(releaseJson('v9.9.9')),
      settings: InMemoryUpdateSettingsStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: MmCutTheme.dark(),
        home: HomeScreen(
          library: InMemoryProjectLibraryStore(),
          updateChecker: checker,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Update v9.9.9 available'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.textContaining('Check for updates'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Update v9.9.9'), findsNothing);
  });

  testWidgets('no banner when up to date', (tester) async {
    final checker = UpdateChecker(
      fetcher: FakeFetcher(releaseJson('v$appVersion')),
      settings: InMemoryUpdateSettingsStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: MmCutTheme.light(),
        home: HomeScreen(
          library: InMemoryProjectLibraryStore(),
          updateChecker: checker,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('available'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
