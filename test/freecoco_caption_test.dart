import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/auto_caption.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/sidecar.dart';

void main() {
  test('freecoco is first/default caption model, pinned hosted', () {
    final catalog = modelCatalog
        .where((m) => m.job == AiJobKind.autoCaption)
        .toList();
    expect(catalog.first.id, freecocoModelId);
    expect(catalog[1].id, freecocoVocabId);
    for (final m in catalog.take(2)) {
      expect(m.installable, isTrue, reason: m.id);
      expect(
        m.downloadUrl,
        contains('hidecard/mm-speech/releases/download/models-v1/'),
      );
      expect(m.sha256!.length, 64);
    }
    // Whisper options remain for English/multilingual.
    expect(catalog.map((m) => m.id), contains('whisper-base'));
  });

  test('parseFreecocoJson segments to cues', () {
    final cues = parseFreecocoJson(
      '{"segments":[{"startMs":0,"endMs":2400,"text":"မင်္ဂလာပါ"},'
      '{"startMs":2400,"endMs":5000,"text":"နေကောင်းလား"},'
      '{"startMs":5000,"endMs":5000,"text":"bad"},'
      '{"startMs":6000,"endMs":7000,"text":"  "}]}',
    );
    expect(cues.length, 2);
    expect(cues.first.start, 0);
    expect(cues.first.end, 2.4);
    expect(cues.last.text, 'နေကောင်းလား');
    expect(() => parseFreecocoJson('{}'), throwsFormatException);
    final timed = parseFreecocoJson(
      '{"segments":[{"startMs":0,"endMs":2000,"text":"ကခ၊ ဂ။",'
      '"words":[{"startMs":0,"endMs":900,"text":"ကခ၊"},'
      '{"startMs":1000,"endMs":1800,"text":"ဂ။"},'
      '{"startMs":1900,"endMs":1900,"text":"bad"}]}]}',
    );
    expect(timed.single.words.length, 2);
    expect(timed.single.words.last.start, 1.0);
    expect(timed.single.words.last.end, 1.8);
  });

  test('freecoco args + sidecar tool', () {
    expect(
      freecocoArgs(
        modelPath: 'm.onnx',
        vocabPath: 'v.json',
        wavPath: 'a.wav',
        outputJsonPath: 'o.json',
      ),
      [
        '--model',
        'm.onnx',
        '--vocab',
        'v.json',
        '--wav',
        'a.wav',
        '--output',
        'o.json',
      ],
    );
    expect(SidecarTool.asrRunner.binaryName, 'mm-cut-asr');
    expect(SidecarTool.asrRunner.androidLibName, 'libmm_cut_asr.so');
  });
}
