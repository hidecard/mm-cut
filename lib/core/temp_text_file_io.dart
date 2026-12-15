library;

import 'dart:io';

Future<String?> writeTempTextFile(String name, String content) async {
  final dir = await Directory.systemTemp.createTemp('mm-cut-');
  final file = File('${dir.path}/$name');
  await file.writeAsString(content, flush: true);
  return file.path;
}
