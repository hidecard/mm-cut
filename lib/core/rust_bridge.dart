/// flutter_rust_bridge wiring (stage 2, step 1).
///
/// Generated bindings live in `lib/src/rust/` (from `rust_core/src/api.rs`
/// via flutter_rust_bridge_codegen 2.11.1; config in
/// `flutter_rust_bridge.yaml`). Native library linking (cargokit per
/// platform + web wasm) is the next step — until it lands and is
/// CI-verified, [tryInitRustCore] fails honestly and the editor keeps
/// using the Dart LocalCoreService implementation. Nothing here fakes
/// a Rust call: [rustCoreReady] is true only after a real init.
library;

import 'package:flutter/foundation.dart';

import '../src/rust/frb_generated.dart';

bool _rustCoreReady = false;

/// True only when the Rust core library actually loaded.
bool get rustCoreReady => _rustCoreReady;

/// Attempts to load the Rust core. Returns false (Dart fallback stays in
/// charge) on web — wasm build pending — and whenever the native library
/// is not linked yet.
Future<bool> tryInitRustCore() async {
  if (_rustCoreReady) return true;
  if (kIsWeb) return false;
  try {
    await RustLib.init();
    _rustCoreReady = true;
  } catch (_) {
    _rustCoreReady = false;
  }
  return _rustCoreReady;
}
