/// Web export executor: honest unavailable, never faked.
library;

import 'export_executor.dart';

ExportExecutor createDefaultExportExecutor() =>
    const UnavailableExportExecutor();
