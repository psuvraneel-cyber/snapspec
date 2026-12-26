package com.suvraneel.snapspec

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Receives files from Android's "Share" menu (ACTION_SEND / ACTION_SEND_MULTIPLE)
 * or "Open with" (ACTION_VIEW), copies them into an isolated cache directory and
 * hands their paths to Dart on the "snapspec/share" channel. Nothing leaves the device.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var updateController: PlayUpdateController? = null
    private var initialHandled = false
    @Volatile private var lastDroppedTooLarge = 0
    private val shareExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updateController = PlayUpdateController(this, flutterEngine.dartExecutor.binaryMessenger)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialShare" -> {
                        if (initialHandled) {
                            result.success(emptyList<Map<String, String>>())
                        } else {
                            initialHandled = true
                            val pending = intent
                            shareExecutor.execute {
                                val res = readShared(pending)
                                lastDroppedTooLarge += res.droppedTooLarge
                                runOnUiThread { result.success(res.files) }
                            }
                        }
                    }
                    "takeDroppedShareCount" -> {
                        val count = lastDroppedTooLarge
                        lastDroppedTooLarge = 0
                        result.success(count)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val ch = channel
        if (ch == null) {
            initialHandled = false
            return
        }
        shareExecutor.execute {
            val res = readShared(intent)
            runOnUiThread {
                if (res.files.isNotEmpty()) {
                    channel?.invokeMethod("onShare", res.files)
                }
                if (res.droppedTooLarge > 0) {
                    channel?.invokeMethod("onShareDropped", res.droppedTooLarge)
                }
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (updateController?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        updateController?.dispose()
        updateController = null
        shareExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun extractUris(intent: Intent): List<Uri> {
        val list = linkedSetOf<Uri>()
        when (intent.action) {
            Intent.ACTION_SEND -> {
                val streamUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
                }
                if (streamUri != null) list.add(streamUri)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val streamUris = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                }
                if (streamUris != null) list.addAll(streamUris)
            }
            Intent.ACTION_VIEW -> {
                intent.data?.let { list.add(it) }
            }
        }
        val clip = intent.clipData
        if (list.isEmpty() && clip != null) {
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i)?.uri?.let { list.add(it) }
            }
        }
        return list.toList()
    }

    private fun isBlockedFileUri(uri: Uri): Boolean {
        if (!"file".equals(uri.scheme, ignoreCase = true)) return false
        val rawPath = uri.path ?: return true
        return try {
            val target = File(rawPath).canonicalPath
            val privateRoots = listOfNotNull(
                applicationInfo.dataDir,
                filesDir?.absolutePath,
                cacheDir?.absolutePath,
                codeCacheDir?.absolutePath,
            ).mapNotNull { root ->
                try { File(root).canonicalPath } catch (_: Exception) { null }
            }
            privateRoots.any { root -> target == root || target.startsWith("$root${File.separator}") }
        } catch (_: Exception) {
            true
        }
    }

    private data class ShareReadResult(
        val files: List<Map<String, String>>,
        val droppedTooLarge: Int,
    )

    private fun readShared(intent: Intent?): ShareReadResult {
        if (intent == null) return ShareReadResult(emptyList(), 0)
        val uris = extractUris(intent)
        if (uris.isEmpty()) return ShareReadResult(emptyList(), 0)

        val sharedRoot = File(cacheDir, "shared").apply { mkdirs() }
        // Prune stale batch directories older than 10 minutes without racing active ones.
        val cutoff = System.currentTimeMillis() - 10L * 60L * 1000L
        sharedRoot.listFiles()?.forEach { child ->
            if (child.isDirectory && child.lastModified() < cutoff) {
                child.deleteRecursively()
            }
        }

        val batchDir = File(sharedRoot, UUID.randomUUID().toString()).apply { mkdirs() }
        val out = mutableListOf<Map<String, String>>()
        var droppedTooLarge = 0
        for ((index, uri) in uris.take(MAX_FILES).withIndex()) {
            if (isBlockedFileUri(uri)) continue
            var target: File? = null
            try {
                val name = displayName(uri) ?: "shared_$index"
                val safe = name.replace(Regex("[^A-Za-z0-9._-]"), "_").take(80)
                val file = File(batchDir, "${index}_$safe")
                target = file
                contentResolver.openInputStream(uri)?.use { input ->
                    file.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var total = 0L
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            total += read
                            if (total > MAX_BYTES) {
                                throw FileTooLargeException()
                            }
                            output.write(buffer, 0, read)
                        }
                    }
                } ?: continue
                out.add(mapOf("path" to file.absolutePath, "name" to name))
            } catch (_: FileTooLargeException) {
                droppedTooLarge++
                target?.delete()
            } catch (_: Exception) {
                // Never leave a partial copy behind (unreadable or over the cap).
                target?.delete()
            }
        }
        if (out.isEmpty()) batchDir.deleteRecursively()
        return ShareReadResult(out, droppedTooLarge)
    }

    private class FileTooLargeException : Exception()

    private fun displayName(uri: Uri): String? = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
            ?: uri.lastPathSegment
    } catch (_: Exception) {
        uri.lastPathSegment
    }

    companion object {
        private const val CHANNEL = "snapspec/share"
        private const val MAX_FILES = 20
        private const val MAX_BYTES = 25L * 1024 * 1024
    }
}
