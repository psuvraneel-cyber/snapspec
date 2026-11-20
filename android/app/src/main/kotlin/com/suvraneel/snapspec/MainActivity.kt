package com.suvraneel.snapspec

import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Receives files from Android's "Share" menu (ACTION_SEND / ACTION_SEND_MULTIPLE),
 * copies them into the app cache and hands their paths to Dart on the
 * "snapspec/share" channel. Nothing leaves the device.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var initialHandled = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialShare" -> {
                        if (initialHandled) {
                            result.success(emptyList<Map<String, String>>())
                        } else {
                            initialHandled = true
                            Thread {
                                val files = readShared(intent)
                                runOnUiThread { result.success(files) }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        Thread {
            val files = readShared(intent)
            if (files.isNotEmpty()) {
                runOnUiThread { channel?.invokeMethod("onShare", files) }
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun readShared(intent: Intent?): List<Map<String, String>> {
        if (intent == null) return emptyList()
        val uris: List<Uri> = when (intent.action) {
            Intent.ACTION_SEND ->
                listOfNotNull(intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)
            Intent.ACTION_SEND_MULTIPLE ->
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: emptyList()
            else -> emptyList()
        }
        if (uris.isEmpty()) return emptyList()

        val dir = File(cacheDir, "shared").apply {
            deleteRecursively()
            mkdirs()
        }
        val out = mutableListOf<Map<String, String>>()
        for ((index, uri) in uris.take(MAX_FILES).withIndex()) {
            var target: File? = null
            try {
                val name = displayName(uri) ?: "shared_$index"
                val safe = name.replace(Regex("[^A-Za-z0-9._-]"), "_").take(80)
                val file = File(dir, "${index}_$safe")
                target = file
                contentResolver.openInputStream(uri)?.use { input ->
                    file.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var total = 0L
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            total += read
                            if (total > MAX_BYTES) throw IllegalStateException("too large")
                            output.write(buffer, 0, read)
                        }
                    }
                } ?: continue
                out.add(mapOf("path" to file.absolutePath, "name" to name))
            } catch (_: Exception) {
                // Never leave a partial copy behind (unreadable or over the cap).
                target?.delete()
                // Skip unreadable or oversized files; Dart reports if none arrive.
            }
        }
        return out
    }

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
