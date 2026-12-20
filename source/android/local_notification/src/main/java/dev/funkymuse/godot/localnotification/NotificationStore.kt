package dev.funkymuse.godot.localnotification

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONObject
import java.io.File

/** One scheduled notification: when it fires (wall clock, ms) and what it says. */
internal data class PendingNotification(
    val id: Int,
    val atMillis: Long,
    val title: String,
    val body: String,
)

/**
 * What is scheduled, on disk.
 *
 * An alarm only carries the id. The text lives here so the receiver can build the
 * notification in a cold process (the game long gone), and so a reboot, which wipes
 * every alarm, can re-arm what was still pending. Re-scheduling an id overwrites its
 * entry, so the newest text always wins.
 */
internal object NotificationStore {

    private const val PREFS = "godot_local_notification"
    private const val KEY_AT = "at"
    private const val KEY_TITLE = "title"
    private const val KEY_BODY = "body"
    private const val ID_PREFIX = "n_"

    private const val KEY_CHANNEL_NAME = "channel_name"
    private const val KEY_CHANNEL_DESCRIPTION = "channel_description"
    private const val DENIED_ONCE_FILE = "godot_local_notification_denied_once"

    private fun prefs(context: Context): SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun put(context: Context, pending: PendingNotification) {
        val json = JSONObject()
            .put(KEY_AT, pending.atMillis)
            .put(KEY_TITLE, pending.title)
            .put(KEY_BODY, pending.body)
        prefs(context).edit().putString(ID_PREFIX + pending.id, json.toString()).apply()
    }

    fun get(context: Context, id: Int): PendingNotification? =
        parse(id, prefs(context).getString(ID_PREFIX + id, null))

    fun remove(context: Context, id: Int) {
        prefs(context).edit().remove(ID_PREFIX + id).apply()
    }

    fun all(context: Context): List<PendingNotification> =
        prefs(context).all.mapNotNull { (key, value) ->
            if (!key.startsWith(ID_PREFIX)) return@mapNotNull null
            val id = key.removePrefix(ID_PREFIX).toIntOrNull() ?: return@mapNotNull null
            parse(id, value as? String)
        }

    private fun parse(id: Int, raw: String?): PendingNotification? {
        if (raw == null) return null
        return runCatching {
            val json = JSONObject(raw)
            PendingNotification(id, json.getLong(KEY_AT), json.getString(KEY_TITLE), json.getString(KEY_BODY))
        }.getOrNull()
    }

    // The channel's user-facing name comes from the game (it is localized there), and a
    // receiver in a cold process has no game to ask — so it is remembered too.
    fun setChannel(context: Context, name: String, description: String) {
        prefs(context).edit()
            .putString(KEY_CHANNEL_NAME, name)
            .putString(KEY_CHANNEL_DESCRIPTION, description)
            .apply()
    }

    fun channelName(context: Context): String? = prefs(context).getString(KEY_CHANNEL_NAME, null)

    fun channelDescription(context: Context): String? = prefs(context).getString(KEY_CHANNEL_DESCRIPTION, null)

    // Android 13+ can't tell "never asked" from "said no for good" on its own:
    // shouldShowRequestPermissionRationale is false for both, and for a prompt closed without
    // an answer too. A first real "no" sets that flag, so it is remembered here; a later "no"
    // with the flag gone is the final one. Kept in noBackupFilesDir: restored onto a new phone,
    // where the permission starts over, it would report a refusal that phone never saw.
    private fun deniedOnceFile(context: Context) = File(context.applicationContext.noBackupFilesDir, DENIED_ONCE_FILE)

    fun markDeniedOnce(context: Context) {
        runCatching { deniedOnceFile(context).createNewFile() }
    }

    fun wasDeniedOnce(context: Context): Boolean = deniedOnceFile(context).exists()
}
