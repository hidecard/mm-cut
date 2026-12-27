/// Bridge-backed core service (stage 2).
///
/// When the Rust core library is linked (cargokit native builds) and
/// `RustLib.init()` succeeded, core calls route through the generated
/// flutter_rust_bridge bindings. Otherwise — web, tests, or a missing
/// native library — every call falls back to the Dart [LocalCoreService],
/// so a missing native lib never crashes the app. Routing is proven by
/// tests with a fake [RustBridgeAdapter]; nothing here fakes a Rust call:
/// [BridgeCoreService.usingBridge] is true only when an adapter is present
/// and has not failed.
library;

import '../src/rust/api.dart' as rust_api;
import '../src/rust/caption.dart' as rust_caption;
import '../src/rust/export.dart' as rust_export;
import '../src/rust/timeline.dart' as rust_timeline;
import 'core_service.dart';
import 'models.dart';

/// The Rust core surface (mirrors `rust_core/src/api.rs`), in app model
/// types so tests can fake it without the native library.
abstract class RustBridgeAdapter {
  Future<String> coreVersion();
  Future<double> totalDuration(List<Clip> clips);
  Future<List<Clip>> splitAt(List<Clip> clips, double t);
  Future<({double start, double end})> trimWindow(
    Clip clip,
    double start,
    double end,
  );
  Future<String> makeSrt(List<CaptionCue> cues);
  Future<List<String>> makeExportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath, {
    String? burnInSrtPath,
  });
}

rust_timeline.Clip _toRustClip(Clip c) => rust_timeline.Clip(
  id: c.id,
  name: c.name,
  sourcePath: c.sourcePath,
  sourceDuration: c.sourceDuration,
  trimStart: c.trimStart,
  trimEnd: c.trimEnd,
  speed: c.effectiveSpeed,
  volume: c.effectiveVolume,
  filter: c.filter.name,
  fadeIn: c.fadeIn,
  fadeOut: c.fadeOut,
  textOverlay: c.textOverlay,
  hasAudio: c.hasAudio,
  kind: c.kind.name,
  imageDuration: c.imageDuration,
  rotationDeg: c.rotationDeg,
  flipH: c.flipH,
  flipV: c.flipV,
  reversed: c.reversed,
  transitionIn: c.transitionIn.name,
  transitionDuration: c.transitionDuration,
  sticker: c.sticker,
  stickerPosition: c.stickerPosition.name,
  freezeFrame: c.freezeFrame,
  freezeDuration: c.freezeDuration,
  noiseReduction: c.noiseReduction,
  animation: c.animation.name,
);

Clip _fromRustClip(rust_timeline.Clip c) => Clip(
  id: c.id,
  name: c.name,
  sourcePath: c.sourcePath,
  sourceDuration: c.sourceDuration,
  trimStart: c.trimStart,
  trimEnd: c.trimEnd,
  speed: c.speed,
  volume: c.volume,
  filter: FilterPreset.fromName(c.filter),
  fadeIn: c.fadeIn,
  fadeOut: c.fadeOut,
  textOverlay: c.textOverlay,
  hasAudio: c.hasAudio,
  kind: ClipKind.fromName(c.kind),
  imageDuration: c.imageDuration,
  rotationDeg: c.rotationDeg,
  flipH: c.flipH,
  flipV: c.flipV,
  reversed: c.reversed,
  transitionIn: TransitionType.fromName(c.transitionIn),
  transitionDuration: c.transitionDuration,
  sticker: c.sticker,
  stickerPosition: StickerPosition.fromName(c.stickerPosition),
  freezeFrame: c.freezeFrame,
  freezeDuration: c.freezeDuration,
  noiseReduction: c.noiseReduction,
  animation: AnimationPreset.fromName(c.animation),
);

/// Real adapter over the generated bindings. Only construct/use after a
/// successful `RustLib.init()` (see `lib/core/rust_bridge.dart`); calls
/// throw if the native library is absent, and [BridgeCoreService] turns
/// that into Dart fallback.
class GeneratedRustBridgeAdapter implements RustBridgeAdapter {
  const GeneratedRustBridgeAdapter();

  @override
  Future<String> coreVersion() => rust_api.coreVersion();

  @override
  Future<double> totalDuration(List<Clip> clips) =>
      rust_api.totalDuration(clips: clips.map(_toRustClip).toList());

  @override
  Future<List<Clip>> splitAt(List<Clip> clips, double t) async {
    final result = await rust_api.splitAt(
      clips: clips.map(_toRustClip).toList(),
      t: t,
    );
    return result.map(_fromRustClip).toList();
  }

  @override
  Future<({double start, double end})> trimWindow(
    Clip clip,
    double start,
    double end,
  ) async {
    final (s, e) = await rust_api.trimWindow(
      clip: _toRustClip(clip),
      start: start,
      end: end,
    );
    return (start: s, end: e);
  }

  @override
  Future<String> makeSrt(List<CaptionCue> cues) => rust_api.makeSrt(
    cues: cues
        .map(
          (c) => rust_caption.CaptionCue(
            id: c.id,
            start: c.start,
            end: c.end,
            text: c.text,
          ),
        )
        .toList(),
  );

  @override
  Future<List<String>> makeExportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath, {
    String? burnInSrtPath,
  }) => rust_api.makeExportPlan(
    clips: clips.map(_toRustClip).toList(),
    settings: rust_export.ExportSettings(
      width: settings.width,
      height: settings.height,
      fps: settings.fps,
      videoBitrateKbps: settings.videoBitrateKbps,
      fitMode: settings.fitMode.name,
      burnInSrtPath: settings.burnCaptions ? (burnInSrtPath ?? '') : '',
      backgroundTrackPath: settings.backgroundTrack?.sourcePath ?? '',
      backgroundTrackVolume: settings.backgroundTrack?.volume ?? 0.5,
      captionStyle: settings.captionStyle.name,
    ),
    outputPath: outputPath,
  );
}

/// Async core gateway used by the editor for split / SRT / export plan /
/// core version. Sync hot paths (playhead, trim sliders) keep using the
/// synchronous [CoreService] directly.
class BridgeCoreService {
  BridgeCoreService({RustBridgeAdapter? adapter, CoreService? fallback})
    : _adapter = adapter,
      _fallback = fallback ?? const LocalCoreService();

  /// Dart-only gateway (web / tests / native lib missing).
  factory BridgeCoreService.fallbackOnly({CoreService? fallback}) =>
      BridgeCoreService(fallback: fallback);

  RustBridgeAdapter? _adapter;
  final CoreService _fallback;

  /// Last bridge failure, if the adapter was dropped after an error.
  Object? lastBridgeError;

  /// True only while a live Rust adapter is in use.
  bool get usingBridge => _adapter != null;

  Future<T> _route<T>(
    Future<T> Function(RustBridgeAdapter adapter) viaBridge,
    T Function() viaFallback,
  ) async {
    final adapter = _adapter;
    if (adapter == null) return viaFallback();
    try {
      return await viaBridge(adapter);
    } catch (e) {
      // Native lib vanished / call failed: drop the adapter permanently
      // for this session and keep the editor working on the Dart core.
      lastBridgeError = e;
      _adapter = null;
      return viaFallback();
    }
  }

  /// Rust core version (e.g. `0.1.3`), or `dart-local` on fallback —
  /// never a fabricated Rust version.
  Future<String> coreVersion() =>
      _route((a) => a.coreVersion(), () => 'dart-local');

  Future<double> totalDuration(List<Clip> clips) => _route(
    (a) => a.totalDuration(clips),
    () => _fallback.totalDuration(clips),
  );

  Future<List<Clip>> splitAt(List<Clip> clips, double t) {
    // Bridge clip schema has no keyframes yet; splitting keyframed
    // clips Dart-side keeps their keyframes (honest routing).
    if (clips.any((c) => c.keyframes.isNotEmpty)) {
      return Future.value(_fallback.splitAt(clips, t));
    }
    return _route(
      (a) => a.splitAt(clips, t),
      () => _fallback.splitAt(clips, t),
    );
  }

  Future<({double start, double end})> clampTrim(
    Clip clip,
    double start,
    double end,
  ) => _route(
    (a) => a.trimWindow(clip, start, end),
    () => _fallback.clampTrim(clip, start, end),
  );

  Future<String> captionsToSrt(List<CaptionCue> cues) =>
      _route((a) => a.makeSrt(cues), () => _fallback.captionsToSrt(cues));

  Future<List<String>> exportPlan(
    List<Clip> clips,
    ExportSettings settings,
    String outputPath, {
    String? burnInSrtPath,
  }) {
    // Rust plan models one background track and no keyframes,
    // chroma/mask, background compositing, PIP overlay or
    // final-mix EQ/loudnorm; those chains build Dart-side until
    // the bridge schema grows (honest routing — never silently
    // dropped on native builds).
    if (settings.audioTracks.isNotEmpty ||
        settings.audioEq != AudioEqPreset.none ||
        settings.loudnorm ||
        settings.hasOverlay ||
        clips.any(
          (c) =>
              c.keyframes.isNotEmpty ||
              c.chromaKey != ChromaKeyPreset.none ||
              c.maskShape != MaskShape.none ||
              c.backgroundPath.trim().isNotEmpty,
        )) {
      return Future.value(
        _fallback.exportPlan(
          clips,
          settings,
          outputPath,
          burnInSrtPath: burnInSrtPath,
        ),
      );
    }
    return _route(
      (a) => a.makeExportPlan(
        clips,
        settings,
        outputPath,
        burnInSrtPath: burnInSrtPath,
      ),
      () => _fallback.exportPlan(
        clips,
        settings,
        outputPath,
        burnInSrtPath: burnInSrtPath,
      ),
    );
  }
}
