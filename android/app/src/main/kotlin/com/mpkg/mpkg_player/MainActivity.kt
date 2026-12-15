package com.mpkg.mpkg_player

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 处理「用 mpkg Player 打开 .mpkg」与「+ 选择文件」。
 *
 * Android 给的都是 content:// Uri，Flutter 侧需要真实路径：这里流式复制到应用私有目录
 * files/mpkg_inbox（不用 cache，避免系统清理后媒体库条目失效），再把绝对路径交给 Dart。
 *
 * 注意：不用 file_selector 的 openFiles —— 它在 Android 上会把整个选中文件读进
 * Java byte[] 再跨平台通道传来，几百 MB 的 4K 壁纸封包会直接 OOM 闪退。
 */
class MainActivity : FlutterActivity() {
    private var pendingPath: String? = null
    private var channel: MethodChannel? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingGallery: PendingGallery? = null

    private data class PendingGallery(val path: String, val mime: String, val name: String?, val result: MethodChannel.Result)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mpkg_player/open")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                // 冷启动：排队中的路径取一次就清空，避免重复导入。
                "getInitialPath" -> {
                    result.success(pendingPath)
                    pendingPath = null
                }
                // 打开系统文档选择器（可多选），流式复制后返回路径列表。
                "pickMpkg" -> startPick(result)
                // 导出到系统相册：视频进 Movies/mpkg Player，图片进 Pictures/mpkg Player。
                "addToGallery" -> startAddToGallery(call, result)
                else -> result.notImplemented()
            }
        }
        pendingPath = extractPath(intent)
        // 取过一次就清掉 data，避免 Activity 重建时把同一个文件重复导入。
        setIntent(Intent())
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val path = extractPath(intent)
        setIntent(Intent())
        if (path != null) {
            val current = channel
            if (current == null) {
                pendingPath = path
            } else {
                current.invokeMethod("openMpkg", path)
            }
        }
    }

    private fun startPick(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("busy", "已有文件选择进行中", null)
            return
        }
        pendingPickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        try {
            startActivityForResult(intent, PICK_REQUEST)
        } catch (t: Throwable) {
            pendingPickResult = null
            result.error("no_picker", t.message ?: "无法打开系统文件选择器", null)
        }
    }

    /** 把应用目录里的文件写进系统相册（MediaStore）。Android 10+ 无需存储权限；9 及以下先申请。 */
    private fun startAddToGallery(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val mime = call.argument<String>("mime") ?: "application/octet-stream"
        val name = call.argument<String>("name")
        if (path == null || !File(path).exists()) {
            result.error("args", "要导出的文件不存在", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
            if (pendingGallery != null) {
                result.error("busy", "已有导出正在进行", null)
                return
            }
            pendingGallery = PendingGallery(path, mime, name, result)
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), GALLERY_PERMISSION_REQUEST)
            return
        }
        saveToGalleryAsync(path, mime, name, result)
    }

    @Deprecated("Android permission callback")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != GALLERY_PERMISSION_REQUEST) return
        val pending = pendingGallery ?: return
        pendingGallery = null
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            saveToGalleryAsync(pending.path, pending.mime, pending.name, pending.result)
        } else {
            pending.result.error("permission", "没有存储权限，无法保存到相册", null)
        }
    }

    private fun saveToGalleryAsync(path: String, mime: String, name: String?, result: MethodChannel.Result) {
        Thread {
            val saved = insertToMediaStore(path, mime, name)
            runOnUiThread {
                if (saved != null) result.success(saved) else result.error("export", "保存到相册失败", null)
            }
        }.start()
    }

    private fun insertToMediaStore(path: String, mime: String, name: String?): String? {
        val file = File(path)
        if (!file.exists()) return null
        val isVideo = mime.startsWith("video/")
        val displayName = sanitize(name ?: file.name)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                    val kind = if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "$kind/$GALLERY_ALBUM")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val collection = if (isVideo) {
                    MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                } else {
                    MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                }
                val uri = contentResolver.insert(collection, values) ?: return null
                try {
                    contentResolver.openOutputStream(uri)?.use { output ->
                        file.inputStream().use { input -> input.copyTo(output, 1 shl 20) }
                    } ?: throw IllegalStateException("openOutputStream returned null")
                    values.clear()
                    values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)
                    uri.toString()
                } catch (t: Throwable) {
                    runCatching { contentResolver.delete(uri, null, null) }
                    throw t
                }
            } else {
                val publicDir = Environment.getExternalStoragePublicDirectory(
                    if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
                )
                val dir = File(publicDir, GALLERY_ALBUM).apply { mkdirs() }
                val target = uniqueFile(dir, displayName)
                file.inputStream().use { input -> target.outputStream().use { out -> input.copyTo(out, 1 shl 20) } }
                MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), arrayOf(mime), null)
                target.absolutePath
            }
        } catch (t: Throwable) {
            Log.w(TAG, "insertToMediaStore failed", t)
            null
        }
    }

    @Deprecated("Activity result API kept for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_REQUEST) return
        val result = pendingPickResult ?: return
        pendingPickResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(emptyList<String>())
            return
        }
        // 复制放到后台线程：大封包不卡 UI。
        Thread {
            val paths = ArrayList<String>()
            try {
                val clip = data.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i)?.uri?.let { uri -> copyToInbox(uri)?.let { paths.add(it) } }
                    }
                } else {
                    data.data?.let { uri -> copyToInbox(uri)?.let { paths.add(it) } }
                }
            } catch (_: Throwable) {
            }
            runOnUiThread { result.success(paths) }
        }.start()
    }

    private fun extractPath(intent: Intent?): String? {
        if (intent == null) {
            return null
        }
        val uris = ArrayList<Uri>()
        when (intent.action) {
            Intent.ACTION_VIEW -> intent.data?.let { uris.add(it) }
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)?.let { uris.add(it) }
            }
        }
        return uris.firstNotNullOfOrNull { copyToInbox(it) }
    }

    /** content:// → files/mpkg_inbox/文件名；file:// 直接返回。 */
    private fun copyToInbox(uri: Uri): String? {
        if (uri.scheme == "file") {
            return uri.path
        }
        return try {
            val dir = File(filesDir, "mpkg_inbox").apply { mkdirs() }
            val target = uniqueFile(dir, displayName(uri) ?: "incoming.mpkg")
            val tmp = File(dir, target.name + ".part")
            contentResolver.openInputStream(uri)?.use { input ->
                tmp.outputStream().use { output -> input.copyTo(output, 1 shl 20) }
            } ?: return null
            if (target.exists()) target.delete()
            if (!tmp.renameTo(target)) {
                tmp.copyTo(target, overwrite = true)
                tmp.delete()
            }
            target.absolutePath
        } catch (t: Throwable) {
            Log.w(TAG, "copyToInbox failed", t)
            null
        }
    }

    private fun uniqueFile(dir: File, name: String): File {
        var candidate = File(dir, name)
        if (!candidate.exists()) return candidate
        val dot = name.lastIndexOf('.')
        val base = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        var i = 1
        while (candidate.exists()) {
            candidate = File(dir, "$base ($i)$ext")
            i++
        }
        return candidate
    }

    private fun displayName(uri: Uri): String? {
        contentResolver.query(uri, null, null, null, null)?.use { cursor ->
            val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (index >= 0 && cursor.moveToFirst()) {
                val value = cursor.getString(index)
                if (!value.isNullOrBlank()) {
                    return sanitize(value)
                }
            }
        }
        return uri.lastPathSegment?.let { sanitize(it) }
    }

    private fun sanitize(value: String): String =
        value.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim().ifEmpty { "incoming.mpkg" }

    companion object {
        private const val PICK_REQUEST = 4201
        private const val GALLERY_PERMISSION_REQUEST = 4202
        private const val GALLERY_ALBUM = "mpkg Player"
        private const val TAG = "mpkg"
    }
}
