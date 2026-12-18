package com.example.ai_video_translat

import android.content.ContentValues
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : FlutterActivity() {
    private val channelName = "ai_video_translator/media_store"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveVideoToGallery" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val displayName = call.argument<String>("displayName")
                    if (sourcePath.isNullOrEmpty() || displayName.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "sourcePath and displayName are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val saved = saveToMediaStoreVideo(sourcePath, displayName)
                        result.success(saved)
                    } catch (e: Exception) {
                        result.error("SAVE_FAILED", e.message, null)
                    }
                }
                "saveFileToDownloads" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val displayName = call.argument<String>("displayName")
                    val mimeType = call.argument<String>("mimeType") ?: "application/x-subrip"
                    if (sourcePath.isNullOrEmpty() || displayName.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "sourcePath and displayName are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val saved = saveToDownloads(sourcePath, displayName, mimeType)
                        result.success(saved)
                    } catch (e: Exception) {
                        result.error("SAVE_FAILED", e.message, null)
                    }
                }
                "getAndroidDeviceSeed" -> {
                    val androidId = Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: "unknown"
                    result.success("$androidId::${Build.MANUFACTURER}::${Build.MODEL}::${Build.HARDWARE}")
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun saveToMediaStoreVideo(sourcePath: String, displayName: String): String {
        val srcFile = File(sourcePath)
        if (!srcFile.exists()) throw IllegalStateException("Source video does not exist: $sourcePath")

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, displayName)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/AIVideoTranslator")
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Failed to create MediaStore video entry")

            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(srcFile).use { input ->
                    input.copyTo(out)
                }
            } ?: throw IllegalStateException("Failed to open MediaStore output stream")

            values.clear()
            values.put(MediaStore.Video.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "/storage/emulated/0/Movies/AIVideoTranslator/$displayName"
        } else {
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES), "AIVideoTranslator")
            if (!dir.exists()) dir.mkdirs()
            val dest = File(dir, displayName)
            srcFile.copyTo(dest, overwrite = true)
            MediaScannerConnection.scanFile(applicationContext, arrayOf(dest.absolutePath), arrayOf("video/mp4"), null)
            return dest.absolutePath
        }
    }

    private fun saveToDownloads(sourcePath: String, displayName: String, mimeType: String): String {
        val srcFile = File(sourcePath)
        if (!srcFile.exists()) throw IllegalStateException("Source file does not exist: $sourcePath")

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, displayName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/AIVideoTranslator")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Failed to create MediaStore download entry")

            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(srcFile).use { input ->
                    input.copyTo(out)
                }
            } ?: throw IllegalStateException("Failed to open MediaStore output stream")

            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "/storage/emulated/0/Download/AIVideoTranslator/$displayName"
        } else {
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "AIVideoTranslator")
            if (!dir.exists()) dir.mkdirs()
            val dest = File(dir, displayName)
            srcFile.copyTo(dest, overwrite = true)
            return dest.absolutePath
        }
    }
}
