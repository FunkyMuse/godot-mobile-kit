package dev.funkymuse.godot.share

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.os.SystemClock
import android.util.Log
import androidx.core.content.FileProvider
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.io.File

/**
 * The system share sheet, for text or an image with text.
 *
 * Android never says where the share went, or whether the player shared at all:
 * the chooser reports nothing back without a PendingIntent callback, and even that
 * only names the app picked, not whether anything was sent. So there is no
 * "shared" signal — only `share_failed` when the sheet could not open.
 */
class SharePlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "GodotShare"

        private const val SIGNAL_FAILED = "share_failed"

        // A call while a chooser is opening or open is a second tap: ignored, so two sheets never
        // stack. The guard holds until the game is back from the chooser (it pauses under it), or
        // this long after a launch that never paused the game (a chooser that failed to show, or
        // one slower than this). Longer than a game's own few-second guard, so a slow chooser is
        // never left with both guards open.
        private const val LAUNCH_GUARD_MS = 5000L

        // Shared copies are kept this long, so an app still reading an earlier share (a draft, a
        // slow upload) finds its file; older ones are cleared on the next share.
        private const val KEEP_COPIES_MS = 60 * 60 * 1000L

        // Shared images are copied here first; it must match res/xml/godot_share_paths.xml.
        private const val SHARE_DIR = "godot_share"

        // Must match the provider's authority in AndroidManifest.xml.
        private const val AUTHORITY_SUFFIX = ".godotshare.fileprovider"
    }

    private var launchedAtMs = 0L    // 0 = no chooser opening or open
    private var chooserUp = false    // the game paused after the launch: the chooser is showing

    override fun getPluginName(): String = "GodotShare"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        SignalInfo(SIGNAL_FAILED, String::class.java),
    )

    override fun onMainPause() {
        super.onMainPause()
        synchronized(this) {
            if (launchedAtMs != 0L) {
                chooserUp = true
            }
        }
    }

    // Back from the chooser: the next tap is a new share, however soon it comes.
    override fun onMainResume() {
        super.onMainResume()
        synchronized(this) {
            if (chooserUp) {
                clearLaunch()
            }
        }
    }

    /**
     * Opens the share sheet with [text]. [subject] becomes the email subject and
     * the sheet's preview title where the target app uses one; pass "" for none.
     * Emits `share_failed` if the sheet could not open. Returns false when the call
     * was ignored because a sheet is already open or opening.
     */
    @UsedByGodot
    fun share_text(text: String, subject: String): Boolean {
        return launch("share_text") { _ ->
            Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
                putSubject(subject)
            }
        }
    }

    /**
     * Opens the share sheet with the image file at [path] (an absolute path the game
     * can read), plus [text] as the caption where the target app takes one ("" for
     * none). The image is copied into the app's cache and handed over through a
     * FileProvider, so only that copy is ever exposed. Emits `share_failed` if the
     * file is missing or the sheet could not open. Returns false when the call was
     * ignored because a sheet is already open or opening.
     */
    @UsedByGodot
    fun share_image(path: String, text: String, subject: String): Boolean {
        return launch("share_image") { activity ->
            val source = File(path)
            if (!source.isFile) {
                emitSignal(SIGNAL_FAILED, "no_file")
                return@launch null
            }
            // A fresh name per share: an app still reading an earlier one keeps its own file.
            val dir = File(activity.cacheDir, SHARE_DIR)
            dir.mkdirs()
            val now = System.currentTimeMillis()
            dir.listFiles()?.filter { now - it.lastModified() > KEEP_COPIES_MS }?.forEach { it.delete() }
            val name = "share_$now" + if (source.extension.isEmpty()) "" else ".${source.extension}"
            val copy = source.copyTo(File(dir, name), overwrite = true)
            val uri = FileProvider.getUriForFile(activity, activity.packageName + AUTHORITY_SUFFIX, copy)
            Intent(Intent.ACTION_SEND).apply {
                type = mimeType(copy)
                putExtra(Intent.EXTRA_STREAM, uri)
                if (text.isNotEmpty()) {
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                putSubject(subject)
                // ClipData carries the read grant to the chooser too, so it can show the preview.
                clipData = ClipData.newRawUri(subject, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
    }

    /**
     * Builds the intent on the UI thread and opens the chooser for it (null = already failed).
     * False when ignored as a second tap; a failure is reported by `share_failed` instead.
     */
    private fun launch(call: String, build: (Activity) -> Intent?): Boolean {
        val activity = getActivity()
        if (activity == null) {
            Log.e(TAG, "Activity is null, cannot share")
            emitSignal(SIGNAL_FAILED, "no_activity")
            return true
        }
        val now = SystemClock.elapsedRealtime()
        synchronized(this) {
            if (launchedAtMs != 0L && (chooserUp || now - launchedAtMs < LAUNCH_GUARD_MS)) {
                Log.i(TAG, "$call ignored: a share sheet is already open or opening")
                return false
            }
            launchedAtMs = now
            chooserUp = false
        }
        activity.runOnUiThread {
            runCatching {
                val send = build(activity)
                if (send == null) {   // already reported; nothing is opening
                    synchronized(this) { clearLaunch() }
                    return@runOnUiThread
                }
                // A null chooser title keeps the system's own, already-localised "Share".
                activity.startActivity(Intent.createChooser(send, null))
            }.onFailure { error ->
                Log.e(TAG, "$call failed", error)
                synchronized(this) { clearLaunch() }
                emitSignal(SIGNAL_FAILED, error.message ?: "share_failed")
            }
        }
        return true
    }

    private fun clearLaunch() {
        launchedAtMs = 0L
        chooserUp = false
    }

    private fun Intent.putSubject(subject: String) {
        if (subject.isNotEmpty()) {
            putExtra(Intent.EXTRA_SUBJECT, subject)
            putExtra(Intent.EXTRA_TITLE, subject)
        }
    }

    private fun mimeType(file: File): String = when (file.extension.lowercase()) {
        "png" -> "image/png"
        "jpg", "jpeg" -> "image/jpeg"
        "webp" -> "image/webp"
        else -> "image/*"
    }
}
