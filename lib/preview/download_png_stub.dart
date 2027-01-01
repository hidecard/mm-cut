import 'dart:typed_data';

/// Non-web: no browser download; caller shows the captured image.
bool downloadPng(Uint8List bytes, String filename) => false;
