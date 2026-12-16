package com.hidecard.mm_cut

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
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
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

class MainActivity : FlutterActivity() {
    // Voiceover recorder state (AudioRecord -> WAV on a thread).
    private var voiceThread: Thread? = null
    @Volatile private var voiceRecording = false
    private var voiceFile: File? = null
    private var voiceBytes: Long = 0
    private var pendingRecordResult: MethodChannel.Result? = null
    private var pendingRecordPath: String? = null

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
                    "startVoiceRecording" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("bad_args", "path is required", null)
                        } else if (voiceRecording) {
                            result.error("recording", "Already recording", null)
                        } else if (ContextCompat.checkSelfPermission(
                                this, Manifest.permission.RECORD_AUDIO,
                            ) == PackageManager.PERMISSION_GRANTED
                        ) {
                            startVoiceRecording(File(path), result)
                        } else {
                            pendingRecordResult = result
                            pendingRecordPath = path
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                4101,
                            )
                        }
                    }
                    "stopVoiceRecording" -> {
                        val file = stopVoiceRecording()
                        if (file == null) {
                            result.success(null)
                        } else {
                            result.success(
                                mapOf(
                                    "path" to file.absolutePath,
                                    "durationSeconds" to
                                        voiceBytes / (44100.0 * 2),
                                ),
                            )
                        }
                    }
                    "cancelVoiceRecording" -> {
                        val file = stopVoiceRecording()
                        file?.delete()
                        result.success(true)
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
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 4101) return
        val result = pendingRecordResult
        val path = pendingRecordPath
        pendingRecordResult = null
        pendingRecordPath = null
        if (result == null || path == null) return
        if (grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        ) {
            startVoiceRecording(File(path), result)
        } else {
            result.error(
                "permission",
                "Microphone permission denied. Allow it in " +
                    "Settings > Apps > Mm Cut > Permissions, then " +
                    "tap Record again.",
                null,
            )
        }
    }

    /// Record 44.1kHz mono 16-bit PCM to a WAV file. The header
    /// is patched with the real size on stop.
    private fun startVoiceRecording(file: File, result: MethodChannel.Result) {
        val sampleRate = 44100
        val minBuffer = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuffer <= 0) {
            result.error("recording", "Microphone unavailable", null)
            return
        }
        val recorder = try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuffer * 2,
            )
        } catch (e: SecurityException) {
            result.error("permission", "Microphone permission denied", null)
            return
        }
        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            result.error("recording", "Microphone unavailable", null)
            return
        }
        file.parentFile?.mkdirs()
        voiceFile = file
        voiceBytes = 0
        voiceRecording = true
        voiceThread = Thread {
            val out = FileOutputStream(file)
            out.write(ByteArray(44)) // header placeholder
            val buffer = ByteArray(minBuffer)
            recorder.startRecording()
            while (voiceRecording) {
                val read = recorder.read(buffer, 0, buffer.size)
                if (read > 0) {
                    out.write(buffer, 0, read)
                    voiceBytes += read
                }
            }
            recorder.stop()
            recorder.release()
            out.close()
            writeWavHeader(file, sampleRate, voiceBytes)
        }.apply { start() }
        result.success(true)
    }

    private fun stopVoiceRecording(): File? {
        if (!voiceRecording) return null
        voiceRecording = false
        voiceThread?.join(3000)
        voiceThread = null
        val file = voiceFile
        voiceFile = null
        return if (file != null && voiceBytes > 0) file else null
    }

    private fun writeWavHeader(file: File, sampleRate: Int, dataBytes: Long) {
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray())
        header.putInt((36 + dataBytes).toInt())
        header.put("WAVE".toByteArray())
        header.put("fmt ".toByteArray())
        header.putInt(16)
        header.putShort(1) // PCM
        header.putShort(1) // mono
        header.putInt(sampleRate)
        header.putInt(sampleRate * 2)
        header.putShort(2)
        header.putShort(16)
        header.put("data".toByteArray())
        header.putInt(dataBytes.toInt())
        RandomAccessFile(file, "rw").use {
            it.seek(0)
            it.write(header.array())
        }
    }
}
