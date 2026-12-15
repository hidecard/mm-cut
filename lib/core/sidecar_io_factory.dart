/// Native sidecar runner factories (dart:io platforms). One shared
/// locator so every panel sees the same resolved paths.
library;

import 'ai_jobs.dart';
import 'ai_voice.dart';
import 'auto_caption.dart';
import 'background_remove.dart';
import 'sidecar.dart';
import 'sidecar_io.dart';

final SidecarLocator _locator = SidecarLocator();

WhisperRunner createDefaultWhisperRunner() => createWhisperRunner(_locator);

MattingRunner createDefaultMattingRunner() => createMattingRunner(_locator);

TtsRunner createDefaultTtsRunner() => createTtsRunner(_locator);

ClipThumbnailProvider createDefaultThumbnailProvider() =>
    FfmpegThumbnailProvider(locator: _locator);

BackgroundRemoveJob createDefaultBackgroundRemoveJob() =>
    createBackgroundRemoveJob(_locator);

AutoCaptionJob createDefaultAutoCaptionJob() => createAutoCaptionJob(_locator);
