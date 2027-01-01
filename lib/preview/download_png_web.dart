import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('document.createElement')
external JSObject _createElement(String tag);

extension type _Anchor(JSObject _) implements JSObject {
  external set href(String value);
  external set download(String value);
  external void click();
}

/// Web: trigger a browser download of the captured PNG.
bool downloadPng(Uint8List bytes, String filename) {
  final anchor = _Anchor(_createElement('a'));
  anchor.href = 'data:image/png;base64,${base64Encode(bytes)}';
  anchor.download = filename;
  anchor.click();
  return true;
}
