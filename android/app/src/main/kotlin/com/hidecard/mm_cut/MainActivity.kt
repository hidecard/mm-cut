package com.hidecard.mm_cut

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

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
                    "saveToGallery" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("bad_args", "path is required", null)
                        } else {
                            Thread {
                                try {
                                    val location = saveToGallery(File(path))
                                    runOnUiThread { result.success(location) }
                                } catch (e: Exception) {
                                    runOnUiThread {
                                        result.error("gallery", e.message, null)
                                    }
                                }
                            }.start()
                        }
                    }
                    "shareFile" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("bad_args", "path is required", null)
                        } else {
                            try {
                                shareFile(File(path))
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("share", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// Copy an exported video into Movies/Mm Cut so it shows in
    /// the gallery. Android 10+ uses MediaStore (no permission);
    /// Android 9 and below writes the public Movies folder
    /// (WRITE_EXTERNAL_STORAGE, maxSdkVersion 28 in the manifest).
    private fun saveToGallery(source: File): String {
        require(source.exists()) { "Export file not found: ${source.path}" }
        val name = source.name
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, name)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(
                    MediaStore.Video.Media.RELATIVE_PATH,
                    Environment.DIRECTORY_MOVIES + "/Mm Cut",
                )
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri: Uri = resolver.insert(
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                values,
            ) ?: throw IllegalStateException("MediaStore insert failed")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(source).use { it.copyTo(out) }
                } ?: throw IllegalStateException("Cannot open gallery file")
                values.clear()
                values.put(MediaStore.Video.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return "Movies/Mm Cut/$name"
        }
        @Suppress("DEPRECATION")
        val dir = File(
            Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_MOVIES,
            ),
            "Mm Cut",
        )
        dir.mkdirs()
        val dest = File(dir, name)
        FileInputStream(source).use { input ->
            FileOutputStream(dest).use { input.copyTo(it) }
        }
        @Suppress("DEPRECATION")
        sendBroadcast(
            Intent(Intent.ACTION_MEDIA_SCANNER_SCAN_FILE, Uri.fromFile(dest)),
        )
        return "Movies/Mm Cut/$name"
    }

    private fun shareFile(source: File) {
        require(source.exists()) { "Export file not found: ${source.path}" }
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            source,
        )
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "video/mp4"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, "Share video"))
    }
}
