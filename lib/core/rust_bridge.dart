/// flutter_rust_bridge wiring (stage 2).
///
/// Generated bindings live in `lib/src/rust/` (from `rust_core/src/api.rs`
/// via flutter_rust_bridge_codegen 2.11.1; config in
/// `flutter_rust_bridge.yaml`). Native library linking is done by the
/// cargokit FFI plugin in `rust_builder/` (Android/iOS/Linux/macOS/
/// Windows); web has no wasm build yet. [tryInitRustCore] only reports
/// ready after a real init **and** a real `core_version()` round-trip —
/// otherwise the editor keeps using the Dart LocalCoreService through
/// [BridgeCoreService] fallback. Nothing here fakes a Rust call.
library;

import 'package:flutter/foundation.dart';

import '../src/rust/api.dart' as rust_api;
import '../src/rust/frb_generated.dart';
import 'bridge_core_service.dart';

bool _rustCoreReady = false;
String? _rustCoreVersion;

/// True only when the Rust core library actually loaded and answered.
bool get rustCoreReady => _rustCoreReady;

/// Version reported by the Rust core itself, null on Dart fallback.
String? get rustCoreVersion => _rustCoreVersion;

/// Attempts to load the Rust core. Returns false (Dart fallback stays in
/// charge) on web — wasm build pending — and whenever the native library
/// is not linked or does not answer.
Future<bool> tryInitRustCore() async {
  if (_rustCoreReady) return true;
  if (kIsWeb) return false;
  try {
    await RustLib.init();
    _rustCoreVersion = await rust_api.coreVersion();
    _rustCoreReady = true;
  } catch (_) {
    _rustCoreReady = false;
    _rustCoreVersion = null;
  }
  return _rustCoreReady;
}

/// Core gateway for the editor: bridge-backed when the Rust core is
/// ready, Dart fallback otherwise. Call after [tryInitRustCore].
BridgeCoreService createCoreGateway() => _rustCoreReady
    ? BridgeCoreService(adapter: const GeneratedRustBridgeAdapter())
    : BridgeCoreService.fallbackOnly();
