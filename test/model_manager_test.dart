import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/media_import.dart';
import 'package:mm_cut/core/model_manager.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/sha256.dart';

class _FakeDownloader implements ModelDownloader {
  _FakeDownloader(this.chunks, {this.error});

  final List<List<int>> chunks;
  final Object? error;
  Uri? requestedUrl;

  @override
  Stream<List<int>> download(Uri url) async* {
    requestedUrl = url;
    if (error != null) throw error!;
    for (final chunk in chunks) {
      yield chunk;
    }
  }
}

ModelSpec _testSpec({String? sha256, int? sizeBytes = 3}) => ModelSpec(
  id: 'test-model',
  job: AiJobKind.autoCaption,
  displayName: 'Test model',
  fileName: 'test.bin',
  approxSizeMb: 1,
  license: 'MIT',
  commercialUseAllowed: true,
  downloadUrl: 'https://example.invalid/test.bin',
  // SHA-256 of "abc".
  sha256:
      sha256 ??
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
  sizeBytes: sizeBytes,
);

void main() {
  group('sha256 known-answer vectors', () {
    test('empty, abc, long message, million a', () {
      expect(
        sha256Hex(const []),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        sha256Hex(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
      expect(
        sha256Hex(List.filled(1000000, 0x61)),
        'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
      );
    });
  });

  group('LocalModelManager', () {
    test(
      'Burmese fine-tunes + whisper + u2netp + Nara + Piper pinned; rest unpinned',
      () {
        for (final (id, size, sha) in [
          (
            'whisper-burmese-base-q5',
            55295450,
            '3ba2d84d5a512c4e391ec45cd50d07d14ffd4b48760e0ab06dd4fcdd3377319e',
          ),
          (
            'whisper-burmese-small-q5',
            175209680,
            'bfe666fdb038b10f9ab7203d01e7d2861b68e0fd65c726eb458260f19720bb8f',
          ),
        ]) {
          final spec = modelCatalog.firstWhere((m) => m.id == id);
          expect(spec.installable, isTrue, reason: id);
          expect(spec.sizeBytes, size, reason: id);
          expect(spec.sha256, sha, reason: id);
          expect(
            spec.downloadUrl,
            startsWith(
              'https://github.com/hidecard/mm-cut/releases/download/models-v1/',
            ),
            reason: id,
          );
        }
        // freecoco is first = recommended Burmese caption model.
        expect(
          modelCatalog.firstWhere((m) => m.job == AiJobKind.autoCaption).id,
          'freecoco-asr-fp16',
        );
        final base = modelCatalog.firstWhere((m) => m.id == 'whisper-base');
        expect(base.installable, isTrue);
        expect(base.unavailableReason, isNull);
        expect(base.sizeBytes, 147951465);
        expect(
          base.sha256,
          '60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe',
        );
        expect(
          base.downloadUrl,
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin',
        );
        expect(base.cachePath, 'models/whisper-base/ggml-base.bin');
        final small = modelCatalog.firstWhere((m) => m.id == 'whisper-small');
        expect(small.installable, isTrue);
        expect(small.sizeBytes, 487601967);
        expect(
          small.sha256,
          '1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b',
        );
        expect(
          small.downloadUrl,
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin',
        );
        expect(small.cachePath, 'models/whisper-small/ggml-small.bin');
        final u2netp = modelCatalog.firstWhere((m) => m.id == 'u2netp');
        expect(u2netp.installable, isTrue);
        expect(u2netp.sizeBytes, 4574861);
        expect(
          u2netp.sha256,
          '309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8',
        );
        expect(u2netp.cachePath, 'models/u2netp/u2netp.onnx');
        final shoon = modelCatalog.firstWhere((m) => m.id == 'nara-mini-shoon');
        expect(shoon.installable, isTrue);
        expect(shoon.sizeBytes, 173121142);
        for (final (id, size, sha) in [
          (
            'nara-mini-thazin',
            173128771,
            '7a5ebd0fada86a1c603d644a1964b41602593a59d337ab2b5380fc26225854ea',
          ),
          (
            'nara-mini-ko-banyar',
            173125747,
            'dbddc4d0f17787ac4f29806d0c0a05317bc1560acaaf23f5fd56a25e65b31f73',
          ),
          (
            'nara-mini-htet-myat',
            173127303,
            'e8eb76f4f08e5f5863ecb0153e7bde346e54b3eb5478c37c08ce4eb0a773a919',
          ),
        ]) {
          final spec = modelCatalog.firstWhere((m) => m.id == id);
          expect(spec.installable, isTrue, reason: id);
          expect(spec.sizeBytes, size, reason: id);
          expect(spec.sha256, sha, reason: id);
        }
        for (final (id, size, sha) in [
          (
            'piper-en-ljspeech',
            63531379,
            '6f52a751e2349abe7a76735eb09dc1875298c77ea2342ffd2fef79ff81b87f22',
          ),
          (
            'piper-en-config',
            4972,
            '141d612cc0a95ed7efc1ca936b845c2364967f2e9217c5dbfcf69fc4d6c65860',
          ),
          (
            'cmudict-en',
            3618488,
            '81917843c7f44ce2b094ac63873c2c7a4cf802040792c455ba3ca406891c3d22',
          ),
        ]) {
          final spec = modelCatalog.firstWhere((m) => m.id == id);
          expect(spec.installable, isTrue, reason: id);
          expect(spec.sizeBytes, size, reason: id);
          expect(spec.sha256, sha, reason: id);
        }
        final rest = modelCatalog.where(
          (m) =>
              !m.id.startsWith('whisper-burmese-') &&
              !m.id.startsWith('freecoco-') &&
              m.id != 'whisper-base' &&
              m.id != 'whisper-small' &&
              m.id != 'u2netp' &&
              !m.id.startsWith('nara-mini-') &&
              !m.id.startsWith('piper-en-') &&
              m.id != 'cmudict-en',
        );
        expect(rest.every((m) => !m.installable), isTrue);
        expect(rest.every((m) => m.unavailableReason != null), isTrue);
      },
    );

    test(
      'install flow against a local fixture with the pinned shape',
      () async {
        // Same install path the real 148 MB model takes, with fixture
        // bytes standing in for the download (never the real file in CI).
        final payload = utf8.encode('ggml-fixture-bytes');
        final spec = ModelSpec(
          id: 'whisper-base',
          job: AiJobKind.autoCaption,
          displayName: 'fixture',
          fileName: 'ggml-base.bin',
          approxSizeMb: 148,
          license: 'MIT',
          commercialUseAllowed: true,
          downloadUrl: 'https://example.invalid/ggml-base.bin',
          sha256: sha256Hex(payload),
          sizeBytes: payload.length,
        );
        final storage = InMemoryModelStorage();
        final manager = LocalModelManager(
          downloader: _FakeDownloader([payload]),
          storage: storage,
          catalog: [spec],
        );
        await manager.install('whisper-base');
        expect(manager.stateOf('whisper-base'), ModelState.installed);
        expect(
          await manager.installedPathOf('whisper-base'),
          'models/whisper-base/ggml-base.bin',
        );
        expect(await storage.read(spec.cachePath), payload);
      },
    );

    test('install happy path: download, progress, verify, cache', () async {
      final storage = InMemoryModelStorage();
      final downloader = _FakeDownloader([utf8.encode('a'), utf8.encode('bc')]);
      final states = <ModelState>[];
      late LocalModelManager manager;
      manager = LocalModelManager(
        downloader: downloader,
        storage: storage,
        catalog: [_testSpec()],
        onStateChanged: (id) => states.add(manager.stateOf(id)),
      );

      await manager.install('test-model');

      expect(
        downloader.requestedUrl.toString(),
        'https://example.invalid/test.bin',
      );
      expect(manager.stateOf('test-model'), ModelState.installed);
      expect(states, contains(ModelState.downloading));
      expect(states, contains(ModelState.verifying));
      expect(
        await manager.installedPathOf('test-model'),
        'models/test-model/test.bin',
      );
      expect(
        await storage.read('models/test-model/test.bin'),
        utf8.encode('abc'),
      );

      // Re-install is a no-op; remove resets to notInstalled.
      await manager.install('test-model');
      await manager.remove('test-model');
      expect(manager.stateOf('test-model'), ModelState.notInstalled);
      expect(await storage.exists('models/test-model/test.bin'), isFalse);
    });

    test('checksum mismatch fails, discards bytes, can retry', () async {
      final storage = InMemoryModelStorage();
      final manager = LocalModelManager(
        downloader: _FakeDownloader([utf8.encode('xyz')]),
        storage: storage,
        catalog: [_testSpec()],
      );

      await expectLater(manager.install('test-model'), throwsStateError);
      expect(manager.stateOf('test-model'), ModelState.failed);
      expect(manager.failureOf('test-model'), contains('SHA-256 mismatch'));
      expect(await storage.exists('models/test-model/test.bin'), isFalse);
    });

    test('download error lands in failed with reason', () async {
      final manager = LocalModelManager(
        downloader: _FakeDownloader(const [], error: StateError('offline')),
        storage: InMemoryModelStorage(),
        catalog: [_testSpec()],
      );
      await expectLater(manager.install('test-model'), throwsStateError);
      expect(manager.stateOf('test-model'), ModelState.failed);
      expect(manager.failureOf('test-model'), contains('offline'));
    });

    test('unknown model id is rejected everywhere', () async {
      final manager = LocalModelManager(
        downloader: const UnavailableModelDownloader(),
        storage: InMemoryModelStorage(),
      );
      expect(() => manager.stateOf('nope'), throwsArgumentError);
      expect(() => manager.progressOf('nope'), throwsArgumentError);
      await expectLater(manager.install('nope'), throwsArgumentError);
      await expectLater(manager.remove('nope'), throwsArgumentError);
    });

    test('unpinned entry install refuses with reason', () async {
      final manager = LocalModelManager(
        downloader: const UnavailableModelDownloader(),
        storage: InMemoryModelStorage(),
      );
      await expectLater(
        manager.install('mms-tts-mya'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('not installable yet'),
          ),
        ),
      );
      expect(manager.stateOf('mms-tts-mya'), ModelState.notInstalled);
    });
  });

  group('media import prep', () {
    test('kind classification by extension', () {
      expect(mediaKindForPath('/x/clip.MP4'), MediaKind.video);
      expect(mediaKindForPath('song.mp3'), MediaKind.audio);
      expect(mediaKindForPath('photo.jpeg'), MediaKind.image);
      expect(mediaKindForPath('notes.txt'), MediaKind.unknown);
      expect(mediaKindForPath('noext'), MediaKind.unknown);
    });

    test('clip only from real probed duration, never fabricated', () {
      final source = MediaSource(path: '/movies/intro.mp4');
      expect(source.name, 'intro.mp4');
      expect(() => clipFromSource(source, null, id: 'c1'), throwsStateError);
      expect(() => clipFromSource(source, 0, id: 'c1'), throwsStateError);
      final clip = clipFromSource(source, 12.5, id: 'c1');
      expect(clip.sourceDuration, 12.5);
      expect(clip.isDemo, isFalse);
    });

    test('unavailable picker/probe are honest', () async {
      const picker = UnavailableMediaPicker();
      await expectLater(picker.pickVideo(), throwsStateError);
      const probe = UnavailableMediaProbe();
      expect(
        await probe.probeDurationSeconds(MediaSource(path: '/x.mp4')),
        isNull,
      );
    });
  });

  test('friendly install error for DNS failure (no INTERNET perm)', () {
    final msg = friendlyModelInstallError(
      Exception(
        "SocketException: Failed host lookup: 'huggingface.co' "
        '(OS Error: No address associated with hostname, errno = 7)',
      ),
    );
    expect(msg, contains('no connection'));
    expect(msg, contains('အင်တာနက်'));
    expect(msg, contains('Detail:'));
  });
}
