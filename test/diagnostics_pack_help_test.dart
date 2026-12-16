import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/diagnostics.dart';
import 'package:mm_cut/core/diagnostics_io.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/onboarding.dart';
import 'package:mm_cut/core/project_library.dart';
import 'package:mm_cut/core/sha256.dart';
import 'package:mm_cut/core/sidecar.dart';
import 'package:mm_cut/core/sidecar_io.dart';
import 'package:mm_cut/ui/diagnostics_screen.dart';
import 'package:mm_cut/ui/home_screen.dart';

class _FakeDownloader implements ModelDownloader {
  _FakeDownloader(this.payloads);
  final Map<String, List<int>> payloads;
  final List<String> fetched = [];

  @override
  Stream<List<int>> download(Uri url) async* {
    fetched.add(url.toString());
    final bytes = payloads[url.toString()];
    if (bytes == null) throw StateError('HTTP 404');
    yield bytes;
  }
}

ModelSpec _spec(String id, List<int> bytes) => ModelSpec(
  id: id,
  job: AiJobKind.autoCaption,
  displayName: id,
  fileName: '$id.bin',
  approxSizeMb: 1,
  license: 'MIT',
  commercialUseAllowed: true,
  downloadUrl: 'https://example.test/$id',
  sha256: sha256Hex(bytes),
  sizeBytes: bytes.length,
);

void main() {
  test('report text marks OK/FAIL honestly', () {
    final report = DiagnosticsReport(
      generatedAt: DateTime.utc(2026, 12, 16),
      checks: const [
        DiagnosticCheck(name: 'FFmpeg', ok: true, detail: '/bin/ffmpeg'),
        DiagnosticCheck(name: 'TTS', ok: false, detail: 'CANNOT LINK'),
        DiagnosticCheck(name: 'Storage', ok: null, detail: 'unknown'),
      ],
    );
    final text = report.toText();
    expect(text, contains('[OK] FFmpeg'));
    expect(text, contains('[FAIL] TTS: CANNOT LINK'));
    expect(text, contains('OK 1 · FAIL 1'));
  });

  test('probeRan: usage exit proves link, CANNOT LINK fails', () {
    expect(probeRan(2, 'usage: mm-cut-tts --model ...'), isTrue);
    expect(probeRan(0, 'ffmpeg version 7.1'), isTrue);
    expect(
      probeRan(127, 'CANNOT LINK EXECUTABLE: cannot locate symbol'),
      isFalse,
    );
    expect(probeRan(1, ''), isFalse);
  });

  test('runDiagnostics probes each sidecar + filters', () async {
    final locator = SidecarLocator(
      environment: const {},
      executableDir: '/app',
      isWindows: false,
      fileExists: (p) => p.contains('/sidecars/'),
    );
    final report = await runDiagnostics(
      locator: locator,
      storageDir: '/nonexistent-mm-cut-dir',
      probe: (exe, args) async {
        if (args.contains('-filters')) {
          return (
            exitCode: 0,
            output:
                ' T.. drawtext V->V\n T.. subtitles V->V\n'
                ' T.. xfade VV->V\n T.. sidechaincompress AAA->A\n'
                ' T.. silencedetect A->A\n T.. zoompan V->V\n'
                ' T.. afftdn A->A\n',
          );
        }
        if (args.contains('-encoders')) {
          return (exitCode: 0, output: ' V..... libx264 H.264');
        }
        if (exe.contains('mm-cut-tts')) {
          return (exitCode: 127, output: 'CANNOT LINK EXECUTABLE');
        }
        return (exitCode: 0, output: 'version ok');
      },
    );
    final byName = {for (final c in report.checks) c.name: c};
    expect(byName['FFmpeg']!.ok, isTrue);
    expect(byName['TTS runner (ONNX)']!.ok, isFalse);
    expect(byName['FFmpeg filters']!.ok, isTrue);
    expect(byName['FFmpeg H.264 encoder']!.detail, 'libx264');
    expect(SidecarTool.values.length, 6);
  });

  test('ai pack installs sequentially, skips installed, resumes', () async {
    final payloads = {
      for (final id in aiPackModelIds)
        'https://example.test/$id': utf8.encode('bytes-$id'),
    };
    final catalog = [
      for (final id in aiPackModelIds)
        _spec(id, payloads['https://example.test/$id']!),
    ];
    final storage = InMemoryModelStorage();
    // u2netp already on disk: must be skipped.
    await storage.write(catalog[2].cachePath, payloads.values.elementAt(2));
    final downloader = _FakeDownloader(payloads);
    final manager = LocalModelManager(
      downloader: downloader,
      storage: storage,
      catalog: catalog,
    );
    final progress = <AiPackProgress>[];
    await installAiPack(manager, onProgress: progress.add);
    expect(downloader.fetched.length, 3);
    expect(downloader.fetched.join(), isNot(contains('u2netp')));
    expect(progress.last.done, isTrue);
    expect(progress.last.fraction, 1);
    for (final id in aiPackModelIds) {
      expect(manager.stateOf(id), ModelState.installed);
    }
    expect(aiPackSizeBytes(), greaterThan(200 * 1048576));
  });

  testWidgets('diagnostics screen copies report', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final manager = LocalModelManager(
      downloader: _FakeDownloader(const {}),
      storage: InMemoryModelStorage(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticsScreen(
          modelManager: manager,
          reportRunner: () async => DiagnosticsReport(
            generatedAt: DateTime.utc(2026, 12, 16),
            checks: const [
              DiagnosticCheck(name: 'FFmpeg', ok: true, detail: 'ok'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Install AI pack (207 MB)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Copy report · report ကူးရန်'),
      200,
    );
    await tester.tap(find.text('Copy report · report ကူးရန်'));
    await tester.pumpAndSettle();
    expect(copied, contains('[OK] FFmpeg'));
  });

  testWidgets('first launch shows Burmese help once, help button reopens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = InMemoryOnboardingStore();
    final manager = LocalModelManager(
      downloader: _FakeDownloader(const {}),
      storage: InMemoryModelStorage(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          library: InMemoryProjectLibraryStore(),
          onboardingStore: store,
          modelManager: manager,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mm Cut သုံးနည်း · How to use'), findsOneWidget);
    expect(find.textContaining('Project အသစ်ဖွင့်ပါ'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('စတင်မယ် · Start editing'));
    await tester.pumpAndSettle();
    expect(await store.hasSeenHelp(), isTrue);
    expect(find.text('Mm Cut သုံးနည်း · How to use'), findsNothing);
    await tester.tap(find.byTooltip('Help · သုံးနည်း'));
    await tester.pumpAndSettle();
    expect(find.text('Mm Cut သုံးနည်း · How to use'), findsOneWidget);
  });
}
