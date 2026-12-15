import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/sidecar_factory.dart';

import 'core/bridge_core_service.dart';
import 'core/rust_bridge.dart';
import 'ui/editor_screen.dart';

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
    } catch (_) {
      // Channel unavailable: sidecars stay honestly unavailable.
    }
  }
  runApp(MmCutApp(gateway: createCoreGateway()));
}

/// Mm Cut — free, no-API, on-device cross-platform video editor.
///
/// Flutter UI + Rust core (`rust_core/`). Light/dark follows the system;
/// there is no theme toggle by design.
class MmCutApp extends StatelessWidget {
  const MmCutApp({super.key, this.gateway});

  /// Bridge-backed when the Rust core loaded, Dart fallback otherwise.
  final BridgeCoreService? gateway;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0E7C66);
    return MaterialApp(
      title: 'Mm Cut',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: EditorScreen(gateway: gateway),
    );
  }
}
