import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/app_paths.dart';
import 'core/draft_store.dart';
import 'core/project_library.dart';
import 'core/onboarding.dart';
import 'core/model_manager.dart';
import 'core/onboarding_factory.dart';
import 'core/project_library_factory.dart';
import 'core/sidecar_factory.dart';
import 'core/update_check.dart';
import 'core/update_check_factory.dart';

import 'core/bridge_core_service.dart';
import 'core/rust_bridge.dart';
import 'ui/editor_screen.dart';
import 'ui/home_screen.dart';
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
      projectLibrary: createDefaultProjectLibrary(),
      onboardingStore: createDefaultOnboardingStore(),
      updateChecker: createDefaultUpdateChecker(),
    ),
  );
}

/// Mm Cut — free, no-API, on-device cross-platform video editor.
///
/// Flutter UI + Rust core (`rust_core/`). Dark editor theme by
/// default (professional near-black stage); light mode via the
/// top-bar toggle.
class MmCutApp extends StatefulWidget {
  const MmCutApp({
    super.key,
    this.gateway,
    this.draftStore,
    this.projectLibrary,
    this.onboardingStore,
    this.homeModelManager,
    this.updateChecker,
  });

  /// Bridge-backed when the Rust core loaded, Dart fallback otherwise.
  final BridgeCoreService? gateway;

  /// Autosave draft store; null in tests (autosave off).
  final DraftStore? draftStore;

  /// Projects library: when set, the app opens on the home
  /// screen (projects + templates); null keeps the editor-first
  /// flow used by tests.
  final ProjectLibraryStore? projectLibrary;
  final OnboardingStore? onboardingStore;

  /// Injectable AI-pack manager for home (tests/screenshots).
  final LocalModelManager? homeModelManager;
  final UpdateChecker? updateChecker;

  @override
  State<MmCutApp> createState() => _MmCutAppState();
}

class _MmCutAppState extends State<MmCutApp> {
  ThemeMode _mode = ThemeMode.dark;

  void _toggleTheme() => setState(
    () => _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mm Cut',
      debugShowCheckedModeBanner: false,
      theme: MmCutTheme.light(),
      darkTheme: MmCutTheme.dark(),
      themeMode: _mode,
      home: widget.projectLibrary != null
          ? HomeScreen(
              library: widget.projectLibrary!,
              gateway: widget.gateway,
              isDark: _mode == ThemeMode.dark,
              onToggleTheme: _toggleTheme,
              onboardingStore: widget.onboardingStore,
              modelManager: widget.homeModelManager,
              updateChecker: widget.updateChecker,
            )
          : EditorScreen(
              gateway: widget.gateway,
              draftStore: widget.draftStore,
              isDark: _mode == ThemeMode.dark,
              onToggleTheme: _toggleTheme,
            ),
    );
  }
}
