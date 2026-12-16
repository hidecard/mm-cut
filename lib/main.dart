import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/app_paths.dart';
import 'core/draft_store.dart';
import 'core/draft_store_factory.dart';
import 'core/sidecar_factory.dart';

import 'core/bridge_core_service.dart';
import 'core/rust_bridge.dart';
import 'ui/editor_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Stage 2: load the Rust core when its native library is linked;
  // otherwise the Dart core implementation stays in charge (honest
  // fallback, see lib/core/rust_bridge.dart).
  await tryInitRustCore();
  // Android: bundled sidecars live in nativeLibraryDir (jniLibs
  // lib*.so). Fetch once so the locator can exec them; failure just
  // leaves the honest not-found status.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      final dir = await const MethodChannel(
        'mm_cut/native',
      ).invokeMethod<String>('nativeLibraryDir');
      setAndroidNativeLibraryDir(dir);
      final dirs = await const MethodChannel(
        'mm_cut/native',
      ).invokeMapMethod<String, String>('appDirs');
      setAppDirs(
        supportDir: dirs?['supportDir'],
        exportDir: dirs?['exportDir'],
      );
    } catch (_) {
      // Channel unavailable: sidecars stay honestly unavailable.
    }
  }
  runApp(
    MmCutApp(
      gateway: createCoreGateway(),
      draftStore: createDefaultDraftStore(),
    ),
  );
}

/// Mm Cut — free, no-API, on-device cross-platform video editor.
///
/// Flutter UI + Rust core (`rust_core/`). Dark editor theme by
/// default (professional near-black stage); light mode via the
/// top-bar toggle.
class MmCutApp extends StatefulWidget {
  const MmCutApp({super.key, this.gateway, this.draftStore});

  /// Bridge-backed when the Rust core loaded, Dart fallback otherwise.
  final BridgeCoreService? gateway;

  /// Autosave draft store; null in tests (autosave off).
  final DraftStore? draftStore;

  @override
  State<MmCutApp> createState() => _MmCutAppState();
}

class _MmCutAppState extends State<MmCutApp> {
  ThemeMode _mode = ThemeMode.dark;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mm Cut',
      debugShowCheckedModeBanner: false,
      theme: MmCutTheme.light(),
      darkTheme: MmCutTheme.dark(),
      themeMode: _mode,
      home: EditorScreen(
        gateway: widget.gateway,
        draftStore: widget.draftStore,
        isDark: _mode == ThemeMode.dark,
        onToggleTheme: () => setState(
          () => _mode = _mode == ThemeMode.dark
              ? ThemeMode.light
              : ThemeMode.dark,
        ),
      ),
    );
  }
}
