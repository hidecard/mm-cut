import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';
import 'package:mm_cut/core/project_library.dart';
import 'package:mm_cut/core/project_library_io.dart';
import 'package:mm_cut/core/project_templates.dart';
import 'package:mm_cut/main.dart';
import 'package:mm_cut/ui/home_screen.dart';

MmCutProject sampleProject() => MmCutProject(
  clips: [
    Clip(
      id: 'c1',
      name: 'Intro',
      sourcePath: 'demo://intro',
      sourceDuration: 12,
    ),
    Clip(id: 'c2', name: 'Main', sourcePath: 'demo://main', sourceDuration: 20),
  ],
  cues: [CaptionCue(id: 'q1', start: 0, end: 3, text: 'Hello')],
);

ProjectEntry entry(String id, String name, int updated) => ProjectEntry(
  id: id,
  name: name,
  updatedAtMs: updated,
  projectJson: sampleProject().encode(),
);

void main() {
  group('project library', () {
    test('entry round-trips with metadata', () {
      final e = ProjectEntry.decode(entry('p1', 'My Vlog', 1000).encode());
      expect(e.name, 'My Vlog');
      expect(e.clipCount, 2);
      expect(e.durationSeconds, 32);
      expect(e.aspect, AspectPreset.vertical);
      expect(e.firstClip?.name, 'Intro');
    });

    test('in-memory store lists newest first, rename + delete', () async {
      final store = InMemoryProjectLibraryStore([
        entry('a', 'Old', 100),
        entry('b', 'New', 200),
      ]);
      expect((await store.listProjects()).map((e) => e.id), ['b', 'a']);
      final renamed = entry('a', 'Renamed', 300);
      await store.saveProject(renamed);
      expect((await store.listProjects()).first.name, 'Renamed');
      await store.deleteProject('a');
      expect((await store.listProjects()).length, 1);
    });

    test('file store persists and migrates legacy draft once', () async {
      final dir = await Directory.systemTemp.createTemp('mmcut-lib-');
      addTearDown(() => dir.delete(recursive: true));
      await File(
        '${dir.path}/draft.mmcut.json',
      ).writeAsString(sampleProject().encode());
      final store = FileProjectLibraryStore(dirPath: dir.path);
      final migrated = await store.listProjects();
      expect(migrated.length, 1);
      expect(migrated.single.name, contains('Restored draft'));
      expect(migrated.single.clipCount, 2);
      expect(await File('${dir.path}/draft.mmcut.json').exists(), isFalse);
      // Second load reads the library file, no duplicate migration.
      expect((await store.listProjects()).length, 1);
      await store.saveProject(entry('x', 'Second', 9999999999999));
      expect((await store.listProjects()).first.name, 'Second');
      await store.deleteProject('x');
      expect((await store.listProjects()).length, 1);
    });

    test('corrupt legacy draft is dropped, home starts empty', () async {
      final dir = await Directory.systemTemp.createTemp('mmcut-lib-');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/draft.mmcut.json').writeAsString('not json');
      final store = FileProjectLibraryStore(dirPath: dir.path);
      expect(await store.listProjects(), isEmpty);
    });
  });

  group('templates', () {
    test('twelve templates with distinct settings + real loops', () {
      expect(projectTemplates.length, 12);
      for (final t in projectTemplates) {
        expect(t.musicLoop, isNotNull, reason: t.id);
        expect(t.burmeseLabel, isNotEmpty);
      }
      final tiktok = projectTemplateById('tiktok-captions')!;
      expect(tiktok.resolutionLabel, '9:16 · 1080×1920');
    });

    test('apply sets aspect/caption/look/music, keeps user text', () {
      final base = sampleProject();
      base.clips.first.textOverlay = 'My own title';
      final track = AudioTrack(
        id: 't1',
        name: 'Upbeat Pluck (bundled loop)',
        sourcePath: '/cache/mm-cut-loop-upbeat-pluck.wav',
      );
      final applied = projectTemplateById(
        'tiktok-captions',
      )!.apply(base, musicTrack: track);
      expect(applied.aspect, AspectPreset.vertical);
      expect(applied.exportHeight, 1920);
      expect(applied.captionStyle, CaptionStylePreset.largeYellow);
      expect(applied.burnCaptions, isTrue);
      expect(applied.fitMode, FitMode.crop);
      expect(applied.clips.first.filter, FilterPreset.vivid);
      expect(applied.clips.first.textOverlay, 'My own title');
      expect(applied.clips[1].transitionIn, TransitionType.fade);
      expect(applied.audioTracks.single.sourcePath, track.sourcePath);
      // Re-applying does not duplicate the music track.
      final again = projectTemplateById(
        'tiktok-captions',
      )!.apply(applied, musicTrack: track);
      expect(again.audioTracks.length, 1);
    });

    test('apply on blank project adds editable sample cue', () {
      final applied = projectTemplateById(
        'youtube-vlog',
      )!.apply(blankProject());
      expect(applied.aspect, AspectPreset.wide);
      expect(applied.cues.single.text, 'Day 1 — My Vlog');
      expect(applied.audioTracks, isEmpty); // no writer = honest skip
    });
  });

  group('home screen', () {
    Future<void> pumpHome(
      WidgetTester tester,
      ProjectLibraryStore store, {
      Size size = const Size(390, 844),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: HomeScreen(
            library: store,
            musicLoopWriter: (loop) async => '/cache/${loop.fileName}',
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists projects + templates, no overlap phone', (tester) async {
      final store = InMemoryProjectLibraryStore([
        entry('a', 'My Vlog', 200),
        entry('b', 'Promo', 100),
      ]);
      await pumpHome(tester, store);
      expect(find.text('New project · ပရောဂျက် အသစ်'), findsOneWidget);
      expect(find.text('TikTok Captions'), findsOneWidget);
      // Templates are a horizontal rail: last card after scrolling.
      await tester.drag(find.byType(ListView).at(1), const Offset(-900, 0));
      await tester.pumpAndSettle();
      expect(find.text('Photo Slideshow'), findsOneWidget);
      expect(find.text('My Vlog'), findsOneWidget);
      expect(find.textContaining('2 clips'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('new project opens empty editor, back returns home', (
      tester,
    ) async {
      final store = InMemoryProjectLibraryStore();
      await pumpHome(tester, store);
      expect(find.textContaining('No projects yet'), findsOneWidget);
      await tester.tap(find.text('New project · ပရောဂျက် အသစ်'));
      await tester.pumpAndSettle();
      // Editor with blank timeline + template chips.
      expect(find.textContaining('No clip yet'), findsOneWidget);
      expect(find.text('Karaoke Sing'), findsOneWidget);
      expect((await store.listProjects()).length, 1);
      await tester.tap(find.byTooltip('Back to projects · ပရောဂျက်များသို့'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Projects ·'), findsOneWidget);
      expect(find.textContaining('Untitled project'), findsOneWidget);
    });

    testWidgets('template tap creates project with music + settings', (
      tester,
    ) async {
      final store = InMemoryProjectLibraryStore();
      await pumpHome(tester, store);
      await tester.tap(find.text('TikTok Captions'));
      await tester.pumpAndSettle();
      final saved = (await store.listProjects()).single;
      expect(saved.name, contains('TikTok Captions'));
      final project = saved.project;
      expect(project.aspect, AspectPreset.vertical);
      expect(project.captionStyle, CaptionStylePreset.largeYellow);
      expect(project.audioTracks.single.name, contains('Upbeat Pluck'));
    });

    testWidgets('rename and delete from project menu', (tester) async {
      final store = InMemoryProjectLibraryStore([entry('a', 'Old Name', 1)]);
      await pumpHome(tester, store);
      // Outer vertical page list; templates rail is a second (horizontal)
      // ListView, so an unqualified finder is ambiguous.
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Project actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'New Name',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await store.listProjects()).single.name, 'New Name');
      // Outer vertical page list; templates rail is a second (horizontal)
      // ListView, so an unqualified finder is ambiguous.
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('New Name'), findsOneWidget);
      await tester.tap(find.byTooltip('Project actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(await store.listProjects(), isEmpty);
    });

    testWidgets('app opens on home when library is set', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MmCutApp(projectLibrary: InMemoryProjectLibraryStore()),
      );
      await tester.pumpAndSettle();
      expect(find.text('New project · ပရောဂျက် အသစ်'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
