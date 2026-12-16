import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/draft_store.dart';
import 'package:mm_cut/core/draft_store_io.dart';
import 'package:mm_cut/core/export_executor.dart';
import 'package:mm_cut/core/export_output.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/ui/editor_screen.dart';

class _FakeDraftStore implements DraftStore {
  _FakeDraftStore(this.draft);
  String? draft;
  int saves = 0;
  bool cleared = false;

  @override
  Future<String?> loadDraft() async => draft;

  @override
  Future<void> saveDraft(String projectJson) async {
    saves++;
    draft = projectJson;
  }

  @override
  Future<void> clearDraft() async {
    cleared = true;
    draft = null;
  }
}

class _FakeExportOutput implements ExportOutputService {
  final List<String> gallerySaves = [];
  final List<String> shares = [];

  @override
  bool get canSaveToGallery => true;

  @override
  Future<String?> saveToGallery(String path) async {
    gallerySaves.add(path);
    return 'Movies/Mm Cut/${path.split('/').last}';
  }

  @override
  Future<bool> shareFile(String path) async {
    shares.add(path);
    return true;
  }

  @override
  Future<bool> openContainingFolder(String path) async => true;
}

class _DoneExecutor implements ExportExecutor {
  @override
  bool get isAvailable => true;

  @override
  String get statusLabel => 'fake';

  @override
  Stream<ExportProgress> run(
    List<String> ffmpegArgs, {
    double? totalDurationSeconds,
  }) async* {
    yield ExportProgress(
      fraction: 1,
      message: 'done',
      state: ExportState.completed,
      outputPath: ffmpegArgs.last,
    );
  }

  @override
  Future<void> cancel() async {}
}

void main() {
  group('ExportPreset', () {
    test('one tap gives platform-standard resolutions', () {
      final cases = {
        ExportPreset.tiktokReels: (1080, 1920),
        ExportPreset.youtube: (1920, 1080),
        ExportPreset.square: (1080, 1080),
      };
      for (final entry in cases.entries) {
        final preset = entry.key;
        final settings = settingsFor(preset.aspect, preset.exportHeight);
        expect(settings.width, entry.value.$1, reason: preset.label);
        expect(settings.height, entry.value.$2, reason: preset.label);
        expect(preset.resolutionLabel, '${entry.value.$1}×${entry.value.$2}');
      }
    });
  });

  group('FileDraftStore', () {
    test('save/load/clear round-trip, atomic file', () async {
      final dir = await Directory.systemTemp.createTemp('mmcut-draft-');
      addTearDown(() => dir.delete(recursive: true));
      final store = FileDraftStore(dirPath: dir.path);
      expect(await store.loadDraft(), isNull);
      await store.saveDraft('{"v":1}');
      expect(await store.loadDraft(), '{"v":1}');
      expect(File('${dir.path}/draft.mmcut.json.tmp').existsSync(), isFalse);
      await store.clearDraft();
      expect(await store.loadDraft(), isNull);
    });
  });

  testWidgets('draft restored on launch with notice + clear', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = MmCutProject(
      clips: [
        Clip(
          id: 'real-1',
          name: 'My real clip.mp4',
          sourcePath: '/tmp/my.mp4',
          sourceDuration: 9,
        ),
      ],
      cues: const [],
      aspect: AspectPreset.wide,
      exportHeight: 1080,
    );
    final store = _FakeDraftStore(project.encode());
    await tester.pumpWidget(MaterialApp(home: EditorScreen(draftStore: store)));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Draft restored'), findsOneWidget);
    expect(find.textContaining('My real clip.mp4'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Clear draft'));
    await tester.pump();
    expect(store.cleared, isTrue);
    expect(find.textContaining('Draft restored'), findsNothing);
    await tester.pump(const Duration(seconds: 5)); // snack timer
  });

  testWidgets('edit autosaves draft debounced', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = _FakeDraftStore(null);
    await tester.pumpWidget(MaterialApp(home: EditorScreen(draftStore: store)));
    await tester.pump();
    await tester.tap(find.byTooltip('Add clip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add demo clip').last);
    await tester.pump();
    expect(store.saves, 0); // debounced, not yet written
    await tester.pump(const Duration(milliseconds: 900));
    expect(store.saves, 1);
    expect(store.draft, contains('Demo clip 4'));
  });

  testWidgets('export preset + gallery save + share', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final output = _FakeExportOutput();
    // Draft with one real clip so export is allowed.
    final project = MmCutProject(
      clips: [
        Clip(
          id: 'real-1',
          name: 'clip.mp4',
          sourcePath: '/tmp/clip.mp4',
          sourceDuration: 5,
        ),
      ],
      cues: const [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          draftStore: _FakeDraftStore(project.encode()),
          exportExecutor: _DoneExecutor(),
          exportOutput: output,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Export').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('TikTok / Reels'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('YouTube 16:9'));
    await tester.tap(find.textContaining('YouTube 16:9'));
    await tester.pump();
    expect(find.textContaining('1920×1080'), findsWidgets);

    await tester.scrollUntilVisible(
      find.text('Export video').last,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export video').last);
    await tester.pumpAndSettle();
    expect(output.gallerySaves, hasLength(1));
    expect(output.gallerySaves.single, contains('mm-cut-'));
    expect(find.textContaining('Saved to gallery'), findsWidgets);
    await tester.pump(const Duration(seconds: 5)); // dismiss snack
    await tester.scrollUntilVisible(
      find.text('Share'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pump();
    expect(output.shares, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
