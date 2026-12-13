package app.pushit.pushit

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Assisted posting (G2) hands a video the phone kept to the
        // platform's app (lib/data/local/kept_videos.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.pushit/assisted")
            .setMethodCallHandler { call, result ->
                val packages = call.argument<List<String>>("packages").orEmpty()
                try {
                    when (call.method) {
                        "shareVideo" -> result.success(
                            shareVideo(
                                File(call.argument<String>("path")!!),
                                packages,
                                call.argument<String>("caption").orEmpty(),
                            ),
                        )
                        "openApp" -> result.success(openApp(packages))
                        "openLink" -> result.success(
                            openLink(call.argument<String>("url")!!, packages),
                        )
                        else -> result.notImplemented()
                    }
                } catch (error: RuntimeException) {
                    result.error("failed", error.message, null)
                }
            }
    }

    /**
     * Opens the first installed app of [packages] on its own screen, in its
     * own task. False when none is installed: the caller opens the website.
     */
    private fun openApp(packages: List<String>): Boolean {
        for (app in packages) {
            val intent = packageManager.getLaunchIntentForPackage(app) ?: continue
            try {
                startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (_: ActivityNotFoundException) {
                // Gone since the check: try the next one.
            }
        }
        return false
    }

    /**
     * Opens [url], a post's page, in the first installed app of [packages]
     * that takes it, else wherever Android opens links; in its own task
     * either way, not on top of pushIt. False when nothing can open it.
     */
    private fun openLink(url: String, packages: List<String>): Boolean {
        fun view() = Intent(Intent.ACTION_VIEW, Uri.parse(url))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        for (app in packages) {
            val intent = view().setPackage(app)
            if (intent.resolveActivity(packageManager) == null) continue
            try {
                startActivity(intent)
                return true
            } catch (_: ActivityNotFoundException) {
                // Gone since the check: try the next one.
            }
        }
        return try {
            startActivity(view())
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    /**
     * Sends [file] to the first installed app of [packages], or else to
     * Android's share menu. Answers "app", "shareSheet" or "missing" (no
     * such file).
     */
    private fun shareVideo(file: File, packages: List<String>, caption: String): String {
        if (!file.isFile) return "missing"
        val uri = FileProvider.getUriForFile(this, "$packageName.assisted", file)
        // FileProvider says application/octet-stream for an extension it
        // does not know; the apps only take a video type.
        val mimeType = contentResolver.getType(uri)?.takeIf { it.startsWith("video/") } ?: "video/*"
        fun send() = Intent(Intent.ACTION_SEND).apply {
            type = mimeType
            putExtra(Intent.EXTRA_STREAM, uri)
            if (caption.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, caption)
            clipData = ClipData.newRawUri(null, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        for (app in packages) {
            val intent = send().setPackage(app)
            if (intent.resolveActivity(packageManager) == null) continue
            try {
                startActivity(intent)
                return "app"
            } catch (_: ActivityNotFoundException) {
                // Gone since the check: try the next one.
            }
        }
        startActivity(Intent.createChooser(send(), null))
        return "shareSheet"
    }
}
