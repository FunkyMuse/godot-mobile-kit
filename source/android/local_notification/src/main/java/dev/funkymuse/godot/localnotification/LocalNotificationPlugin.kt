package dev.funkymuse.godot.localnotification

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.Calendar

/**
 * Local (on-device) notifications: schedule one for later, cancel it, ask permission.
 *
 * No server and no push token — the game decides what to say and when, and the phone
 * delivers it even if the game is not running. Each notification is a one-shot keyed by
 * an int id; scheduling an id again replaces it. A repeating reminder is the game
 * re-scheduling on each launch, which also lets it stop once the player stops coming.
 */
class LocalNotificationPlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "GodotLocalNotification"

        private const val SIGNAL_PERMISSION_RESULT = "permission_result"
        private const val SIGNAL_PERMISSION_STATUS = "permission_status"

        // Mirrored in the addon's local_notification.gd (Status enum) — keep them equal.
        private const val STATUS_UNKNOWN = 0   // never decided: request_permission can still ask
        private const val STATUS_GRANTED = 1
        private const val STATUS_DENIED = 2    // only the system settings can turn it back on

        // Any value not used by Godot or another plugin; it only routes the result back here.
        private const val REQUEST_CODE = 0x4C4E
    }

    override fun getPluginName(): String = "GodotLocalNotification"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        SignalInfo(SIGNAL_PERMISSION_RESULT, Boolean::class.javaObjectType),
        SignalInfo(SIGNAL_PERMISSION_STATUS, Int::class.javaObjectType),
    )

    private fun context(): Context? = getActivity()?.applicationContext

    private fun emitOnMain(name: String, vararg args: Any?) {
        val activity = getActivity()
        if (activity == null) {
            Log.e(TAG, "Activity is null, dropping signal $name")
            return
        }
        activity.runOnUiThread { emitSignal(name, *args) }
    }

    /** Names the Android channel users see in system settings. Call before the first schedule. */
    @UsedByGodot
    fun configure_channel(name: String, description: String) {
        val context = context() ?: return
        NotificationStore.setChannel(context, name, description)
        Notifier.ensureChannel(context)
    }

    /** Emits `permission_status` with UNKNOWN, GRANTED or DENIED. Never shows a prompt. */
    @UsedByGodot
    fun check_permission() {
        emitOnMain(SIGNAL_PERMISSION_STATUS, currentStatus())
    }

    private fun currentStatus(): Int {
        val activity = getActivity() ?: return STATUS_UNKNOWN
        val manager = activity.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            // No runtime permission before Android 13: on unless the user switched it off.
            return if (manager?.areNotificationsEnabled() != false) STATUS_GRANTED else STATUS_DENIED
        }
        if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            return if (manager?.areNotificationsEnabled() != false) STATUS_GRANTED else STATUS_DENIED
        }
        // Android shows the prompt twice at most. After one "no" the rationale flag is set and a
        // second ask still shows; after the second it is false again and asking does nothing,
        // which is when only the settings screen helps. A prompt closed with Back is no answer:
        // the flag stays as it was and the prompt can show again.
        if (activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) {
            return STATUS_UNKNOWN
        }
        return if (NotificationStore.wasDeniedOnce(activity)) STATUS_DENIED else STATUS_UNKNOWN
    }

    /** Shows the system prompt when it still can; emits `permission_result(granted)` either way. */
    @UsedByGodot
    fun request_permission() {
        val activity = getActivity()
        if (activity == null) {
            Log.e(TAG, "request_permission: no activity")
            return
        }
        when (currentStatus()) {
            STATUS_GRANTED -> emitOnMain(SIGNAL_PERMISSION_RESULT, true)
            STATUS_DENIED -> emitOnMain(SIGNAL_PERMISSION_RESULT, false)
            else -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.runOnUiThread {
                    activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_CODE)
                }
            } else {
                emitOnMain(SIGNAL_PERMISSION_RESULT, currentStatus() == STATUS_GRANTED)
            }
        }
    }

    override fun onMainRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>?,
        grantResults: IntArray?,
    ) {
        if (requestCode != REQUEST_CODE) return
        val index = permissions?.indexOf(Manifest.permission.POST_NOTIFICATIONS) ?: -1
        val granted = index >= 0 && grantResults != null && index < grantResults.size &&
            grantResults[index] == PackageManager.PERMISSION_GRANTED
        val activity = getActivity()
        if (!granted && activity != null &&
            activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
        ) {
            NotificationStore.markDeniedOnce(activity)   // a first real "no" (one more prompt is left)
        }
        emitOnMain(SIGNAL_PERMISSION_RESULT, granted)
    }

    /**
     * Schedules notification [id] to appear in [delay_seconds] (at least 1). Replaces any
     * pending one with the same id. Without permission it is stored but never shown.
     */
    @UsedByGodot
    fun schedule(id: Int, title: String, body: String, delay_seconds: Int) {
        val context = context() ?: return
        val pending = PendingNotification(
            id,
            System.currentTimeMillis() + delay_seconds.coerceAtLeast(1) * 1000L,
            title,
            body,
        )
        NotificationStore.put(context, pending)
        Notifier.arm(context, pending)
    }

    /**
     * Schedules notification [id] for a wall-clock time in the phone's time zone ([month] 1-12).
     * Unlike a seconds delay, a daylight-saving change in between still lands it at that hour.
     * A time already past is ignored. Replaces any pending one with the same id.
     */
    @UsedByGodot
    fun schedule_at_local(id: Int, title: String, body: String, year: Int, month: Int, day: Int, hour: Int, minute: Int) {
        val context = context() ?: return
        val at = Calendar.getInstance().apply {
            clear()
            set(year, month - 1, day, hour, minute, 0)
        }.timeInMillis
        if (at <= System.currentTimeMillis()) return
        val pending = PendingNotification(id, at, title, body)
        NotificationStore.put(context, pending)
        Notifier.arm(context, pending)
    }

    /** Cancels pending notification [id] and removes it from the shade if it was delivered. */
    @UsedByGodot
    fun cancel(id: Int) {
        val context = context() ?: return
        NotificationStore.remove(context, id)
        Notifier.disarm(context, id)
        Notifier.clearDelivered(context, id)
    }

    /** Cancels every pending notification this kit scheduled and clears its delivered ones. */
    @UsedByGodot
    fun cancel_all() {
        val context = context() ?: return
        for (pending in NotificationStore.all(context)) {
            NotificationStore.remove(context, pending.id)
            Notifier.disarm(context, pending.id)
        }
        Notifier.clearDelivered(context)
    }

    /** Opens this app's notification settings: the only way back after a firm "no". */
    @UsedByGodot
    fun open_settings() {
        val activity = getActivity() ?: return
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + activity.packageName))
        }
        activity.runOnUiThread {
            runCatching { activity.startActivity(intent) }
                .onFailure { Log.e(TAG, "open_settings failed", it) }
        }
    }
}
