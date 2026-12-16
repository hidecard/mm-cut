/// Web export output: no gallery/share/folder access.
library;

import 'export_output.dart';

ExportOutputService createDefaultExportOutput() =>
    const UnavailableExportOutput();
