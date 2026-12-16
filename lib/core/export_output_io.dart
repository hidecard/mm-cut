/// Native export output: Android goes through the `mm_cut/native`
/// method channel (MediaStore insert + ACTION_SEND share sheet,
/// see MainActivity.kt); desktop opens the containing folder with
/// the OS file manager.
library;

import 'dart:io';

import 'package:flutter/services.dart';

import 'export_output.dart';

class NativeExportOutput implements ExportOutputService {
  const NativeExportOutput();

  static const _channel = MethodChannel('mm_cut/native');

  @override
  bool get canSaveToGallery => Platform.isAndroid;

  @override
  Future<String?> saveToGallery(String path) async {
    if (!Platform.isAndroid) return null;
    return _channel.invokeMethod<String>('saveToGallery', {'path': path});
  }

  @override
  Future<bool> shareFile(String path) async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    final ok = await _channel.invokeMethod<bool>('shareFile', {'path': path});
    return ok ?? false;
  }

  @override
  Future<bool> openContainingFolder(String path) async {
    final dir = File(path).parent.path;
    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [dir]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [dir]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [dir]);
      } else {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

ExportOutputService createDefaultExportOutput() => const NativeExportOutput();
