package com.app.attendance_app

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Hosts the `attendance/downloads` channel, which saves a file into the
/// phone's public Downloads folder so it shows up in the Files app.
class MainActivity : FlutterActivity() {
    private val channelName = "attendance/downloads"
    private val storagePermissionRequest = 4711

    // A save waiting for the storage permission (Android 9 and older only).
    private var pendingCall: MethodCall? = null
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "saveToDownloads") {
                    handleSave(call, result)
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun handleSave(call: MethodCall, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            save(call, result)
            return
        }
        if (pendingResult != null) {
            result.error("busy", "A save is already waiting for permission", null)
            return
        }
        pendingCall = call
        pendingResult = result
        requestPermissions(
            arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
            storagePermissionRequest
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != storagePermissionRequest) return
        val call = pendingCall
        val result = pendingResult
        pendingCall = null
        pendingResult = null
        if (call == null || result == null) return
        if (grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        ) {
            save(call, result)
        } else {
            result.error("permission_denied", "Storage permission was denied", null)
        }
    }

    private fun save(call: MethodCall, result: MethodChannel.Result) {
        val name = call.argument<String>("name")
        val bytes = call.argument<ByteArray>("bytes")
        val mime = call.argument<String>("mime") ?: "application/octet-stream"
        if (name == null || bytes == null) {
            result.error("bad_args", "name and bytes are required", null)
            return
        }
        try {
            val savedName = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                saveWithMediaStore(name, bytes, mime)
            } else {
                saveLegacy(name, bytes, mime)
            }
            result.success(savedName)
        } catch (e: Exception) {
            result.error("save_failed", e.message, null)
        }
    }

    /// Android 10+: no permission needed; Android renames on a clash.
    private fun saveWithMediaStore(name: String, bytes: ByteArray, mime: String): String {
        val resolver = contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("Could not create the file in Downloads")
        try {
            resolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IllegalStateException("Could not open the file for writing")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        resolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) return it.getString(0) }
        return name
    }

    /// Android 9 and older: write straight into the public Downloads folder.
    @Suppress("DEPRECATION")
    private fun saveLegacy(name: String, bytes: ByteArray, mime: String): String {
        val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        if (!dir.exists()) dir.mkdirs()
        val base = name.substringBeforeLast('.')
        val ext = name.substringAfterLast('.', "")
        var file = File(dir, name)
        var n = 1
        while (file.exists()) {
            file = File(dir, if (ext.isEmpty()) "$base ($n)" else "$base ($n).$ext")
            n++
        }
        file.writeBytes(bytes)
        MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), arrayOf(mime), null)
        return file.name
    }
}
