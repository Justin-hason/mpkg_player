package com.mpkg.mpkg_player

import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 处理「用 mpkg Player 打开 .mpkg」的外部请求。
 *
 * Android 的文件管理器 / 分享面板给过来的是 content:// Uri，Flutter 侧只能读真实路径，
 * 所以这里先把文件流式复制到 cache/inbox，再把绝对路径交给 Dart。
 */
class MainActivity : FlutterActivity() {
    private var pendingPath: String? = null
    private var channel: MethodChannel? = null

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

    private fun extractPath(intent: Intent?): String? {
        if (intent == null) {
            return null
        }
        val uri: Uri? =
            when (intent.action) {
                Intent.ACTION_VIEW -> intent.data
                Intent.ACTION_SEND -> {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
                }
                else -> null
            }
        return uri?.let { copyToInbox(it) }
    }

    /** content:// → cache/inbox/文件名；file:// 直接返回路径。 */
    private fun copyToInbox(uri: Uri): String? {
        if (uri.scheme == "file") {
            return uri.path
        }
        return try {
            val name = displayName(uri) ?: "incoming.mpkg"
            val dir = File(cacheDir, "inbox").apply { mkdirs() }
            val target = File(dir, name)
            contentResolver.openInputStream(uri)?.use { input ->
                target.outputStream().use { output -> input.copyTo(output, 1 shl 20) }
            } ?: return null
            target.absolutePath
        } catch (t: Throwable) {
            null
        }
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
}
