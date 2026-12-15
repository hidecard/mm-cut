/// Web sidecar runners: honest unavailable, never faked.
library;

import 'ai_jobs.dart';
import 'export_executor.dart';
import 'ai_voice.dart';
import 'auto_caption.dart';
import 'background_remove.dart';
import 'sidecar.dart';
import 'silence_cut.dart';

const String _webStatus =
    'Sidecar runners need the native app — browsers cannot run '
    'local processes. Model download still works here.';

WhisperRunner createDefaultWhisperRunner() =>
    const UnavailableWhisperRunner(_webStatus);

MattingRunner createDefaultMattingRunner() =>
    const UnavailableMattingRunner(_webStatus);

TtsRunner createDefaultTtsRunner() => const UnavailableTtsRunner(_webStatus);

ClipThumbnailProvider createDefaultThumbnailProvider() =>
    const UnavailableThumbnailProvider();

Future<ProcessHandle> _noProcess(String exe, List<String> args) async =>
    throw StateError(_webStatus);

BackgroundRemoveJob createDefaultBackgroundRemoveJob() => BackgroundRemoveJob(
  ffmpegPath: null,
  starter: _noProcess,
  matting: createDefaultMattingRunner(),
  workDir: '',
  outputDir: '',
  ffmpegMissingMessage: _webStatus,
);

AutoCaptionJob createDefaultAutoCaptionJob() => AutoCaptionJob(
  ffmpegPath: null,
  starter: _noProcess,
  whisper: createDefaultWhisperRunner(),
  wavPath: '',
  ffmpegMissingMessage: _webStatus,
);

SilenceDetector createDefaultSilenceDetector() =>
    const UnavailableSilenceDetector(_webStatus);

void setAndroidNativeLibraryDir(String? dir) {}
