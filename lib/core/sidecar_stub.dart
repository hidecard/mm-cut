/// Web sidecar runners: honest unavailable, never faked.
library;

import 'ai_voice.dart';
import 'auto_caption.dart';
import 'background_remove.dart';
import 'sidecar.dart';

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
