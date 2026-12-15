import 'package:flutter/material.dart';

import 'ui/editor_screen.dart';

void main() {
  runApp(const MmCutApp());
}

/// Mm Cut — free, no-API, on-device cross-platform video editor.
///
/// Flutter UI + Rust core (`rust_core/`). Light/dark follows the system;
/// there is no theme toggle by design.
class MmCutApp extends StatelessWidget {
  const MmCutApp({super.key});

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
      home: const EditorScreen(),
    );
  }
}
