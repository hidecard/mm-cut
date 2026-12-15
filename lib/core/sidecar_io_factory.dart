/// Native sidecar runner factories (dart:io platforms). One shared
/// locator so every panel sees the same resolved paths.
library;

import 'ai_jobs.dart';
import 'ai_voice.dart';
import 'auto_caption.dart';
import 'background_remove.dart';
import 'sidecar.dart';
import 'sidecar_io.dart';
import 'silence_cut.dart';

final SidecarLocator _locator = SidecarLocator();

void setAndroidNativeLibraryDir(String? dir) => androidNativeLibraryDir = dir;

WhisperRunner createDefaultWhisperRunner() => createWhisperRunner(_locator);

MattingRunner createDefaultMattingRunner() => createMattingRunner(_locator);

TtsRunner createDefaultTtsRunner() => createTtsRunner(_locator);

ClipThumbnailProvider createDefaultThumbnailProvider() =>
    FfmpegThumbnailProvider(locator: _locator);

BackgroundRemoveJob createDefaultBackgroundRemoveJob() =>
    createBackgroundRemoveJob(_locator);

AutoCaptionJob createDefaultAutoCaptionJob() => createAutoCaptionJob(_locator);

SilenceDetector createDefaultSilenceDetector() =>
    createSilenceDetector(_locator);
