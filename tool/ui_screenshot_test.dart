import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/main.dart';

Future<void> pumpAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MmCutApp());
  await tester.pump();
}

Future<void> loadRealFonts() async {
  final home = Platform.environment['HOME'] ?? '';
  Future<void> load(String family, List<(String, FontWeight)> paths) async {
    final loader = FontLoader(family);
    for (final (path, _) in paths) {
      final bytes = await File(path).readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  final fonts = '$home/flutter/bin/cache/artifacts/material_fonts';
  await load('Roboto', [
    ('$fonts/Roboto-Regular.ttf', FontWeight.w400),
    ('$fonts/Roboto-Medium.ttf', FontWeight.w500),
    ('$fonts/Roboto-Medium.ttf', FontWeight.w600),
    ('$fonts/Roboto-Bold.ttf', FontWeight.w700),
    ('$fonts/Roboto-Black.ttf', FontWeight.w800),
  ]);
  await load('MaterialIcons', [
    ('$fonts/MaterialIcons-Regular.otf', FontWeight.w400),
  ]);
  await load('Noto Sans Myanmar', [
    (
      '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Regular.ttf',
      FontWeight.w400,
    ),
  ]);
}

void main() {
  setUpAll(loadRealFonts);
  testWidgets('ui phone dark', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-dark.png'),
    );
  });
  testWidgets('ui phone light', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-light.png'),
    );
  });
  testWidgets('ui phone 360 dark no overlap', (tester) async {
    await pumpAt(tester, const Size(360, 740));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone360-dark.png'),
    );
  });
  testWidgets('ui phone panel open (auto captions)', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    await tester.tap(find.text('Auto Cap'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-panel.png'),
    );
  });
  testWidgets('ui phone export presets', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    await tester.tap(find.text('Export').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('TikTok / Reels'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-phone-export.png'),
    );
  });
  testWidgets('ui landscape no overlap', (tester) async {
    await pumpAt(tester, const Size(844, 390));
    expect(tester.takeException(), isNull);
  });
  testWidgets('ui desktop dark', (tester) async {
    await pumpAt(tester, const Size(1280, 800));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-desktop-dark.png'),
    );
  });
  testWidgets('ui desktop light', (tester) async {
    await pumpAt(tester, const Size(1280, 800));
    await tester.tap(find.byTooltip('Switch to light theme'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MmCutApp),
      matchesGoldenFile('../docs/ui-preview/ui-desktop-light.png'),
    );
  });
}
