/// Web media probe: no dart:io, so parse the bytes file_picker loaded.
library;

import 'media_import.dart';

MediaProbe createDefaultMediaProbe() => const BytesMediaProbe();
