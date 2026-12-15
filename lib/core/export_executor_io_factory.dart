/// Native export executor factory (dart:io platforms).
library;

import 'export_executor.dart';
import 'ffmpeg_export_executor_io.dart';

ExportExecutor createDefaultExportExecutor() => ProcessFfmpegExportExecutor();
