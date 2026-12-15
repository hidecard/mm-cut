import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/bridge_core_service.dart';
import 'package:mm_cut/core/models.dart';

/// Fake Rust adapter: records calls and returns sentinel values that the
/// Dart fallback would never produce, proving routing really happened.
class FakeRustAdapter implements RustBridgeAdapter {
  final List<String> calls = [];
  bool failNext = false;

  void _record(String name) {
    calls.add(name);
    if (failNext) {
      failNext = false;
      throw StateError('native library vanished');
    }
  }

  @override
  Future<String> coreVersion() async {
    _record('coreVersion');
    return '9.9.9-rust';
  }

  @override
  Future<double> totalDuration(List<Clip> clips) async {
    _record('totalDuration');
    return 4242;
  }

  @override
  Future<List<Clip>> splitAt(List<Clip> clips, double t) async {
    _record('splitAt');
    return [
      Clip(
        id: 'rust-split',
        name: 'Rust split',
        sourcePath: 'demo://r',
        sourceDuration: 1,
      ),
    ];
  }

  @override
  Future<({double start, double end})> trimWindow(
    Clip clip,
    double start,
    double end,
  ) async {
    _record('trimWindow');
    return (start: 1.25, end: 8.75);
  }

  @override
  Future<String> makeSrt(List<CaptionCue> cues) async {
    _record('makeSrt');
    return 'RUST-SRT';
  }

  @override
  Future<List<String>> makeExportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath, {
    String? burnInSrtPath,
  }) async {
    _record('makeExportPlan');
    return ['rust-ffmpeg', outputPath];
  }
}

void main() {
  final clips = [
    Clip(id: 'a', name: 'A', sourcePath: 'demo://a', sourceDuration: 10),
    Clip(id: 'b', name: 'B', sourcePath: 'demo://b', sourceDuration: 5),
  ];
  final cues = [CaptionCue(id: 'c1', start: 0, end: 2, text: 'Hello')];

  test('routes every core call through the bridge adapter', () async {
    final fake = FakeRustAdapter();
    final gateway = BridgeCoreService(adapter: fake);

    expect(gateway.usingBridge, isTrue);
    expect(await gateway.coreVersion(), '9.9.9-rust');
    expect(await gateway.totalDuration(clips), 4242);
    expect((await gateway.splitAt(clips, 4)).single.id, 'rust-split');
    final trim = await gateway.clampTrim(clips.first, 0, 10);
    expect(trim.start, 1.25);
    expect(trim.end, 8.75);
    expect(await gateway.captionsToSrt(cues), 'RUST-SRT');
    expect(await gateway.exportPlan(clips, const ExportSettings(), 'out.mp4'), [
      'rust-ffmpeg',
      'out.mp4',
    ]);
    expect(fake.calls, [
      'coreVersion',
      'totalDuration',
      'splitAt',
      'trimWindow',
      'makeSrt',
      'makeExportPlan',
    ]);
  });

  test('fallback-only gateway uses Dart core, honest version label', () async {
    final gateway = BridgeCoreService.fallbackOnly();
    expect(gateway.usingBridge, isFalse);
    expect(await gateway.coreVersion(), 'dart-local');
    expect(await gateway.totalDuration(clips), 15);
    expect((await gateway.splitAt(clips, 4)).length, 3);
    expect(await gateway.captionsToSrt(cues), contains('00:00:00,000'));
    final plan = await gateway.exportPlan(
      clips,
      const ExportSettings(),
      'out.mp4',
    );
    expect(plan.first, 'ffmpeg');
  });

  test(
    'bridge failure drops adapter and falls back without crashing',
    () async {
      final fake = FakeRustAdapter()..failNext = true;
      final gateway = BridgeCoreService(adapter: fake);

      // First call fails inside the adapter -> Dart fallback result.
      expect(await gateway.totalDuration(clips), 15);
      expect(gateway.usingBridge, isFalse);
      expect(gateway.lastBridgeError, isA<StateError>());

      // Later calls never touch the dead adapter again.
      expect(await gateway.coreVersion(), 'dart-local');
      expect(fake.calls, ['totalDuration']);
    },
  );
}
