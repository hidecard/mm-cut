package com.hidecard.mm_cut

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Android sidecars ship as jniLibs lib*.so; Dart needs the
        // extracted nativeLibraryDir to exec them (see
        // lib/core/sidecar.dart androidLibName).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mm_cut/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "nativeLibraryDir" ->
                        result.success(applicationInfo.nativeLibraryDir)
                    "appDirs" -> result.success(
                        mapOf(
                            "supportDir" to filesDir.absolutePath,
                            "exportDir" to (getExternalFilesDir(null)?.absolutePath
                                ?: filesDir.absolutePath),
                        ),
                    )
                    else -> result.notImplemented()
                }
            }
    }
}
