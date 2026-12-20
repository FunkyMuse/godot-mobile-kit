package dev.funkymuse.godot.localnotification

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * A reboot wipes every alarm, and an app update may too. Re-arm what is still ahead.
 *
 * One that came due while the phone was off is dropped, not posted late: a reminder
 * meant for the evening has no business going off at whatever hour the phone boots.
 */
class RescheduleReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> Unit
            else -> return
        }
        val now = System.currentTimeMillis()
        for (pending in NotificationStore.all(context)) {
            if (pending.atMillis > now) {
                Notifier.arm(context, pending)
            } else {
                NotificationStore.remove(context, pending.id)
            }
        }
    }
}
