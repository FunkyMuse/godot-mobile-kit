package dev.funkymuse.godot.localnotification

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** An alarm went off: post its notification and forget it. */
class NotificationReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Notifier.ACTION_FIRE) return
        val id = intent.getIntExtra(Notifier.EXTRA_ID, Int.MIN_VALUE)
        if (id == Int.MIN_VALUE) return
        // No entry means it was cancelled after the alarm was handed to the system, or it
        // already fired: either way there is nothing to show.
        val pending = NotificationStore.get(context, id) ?: return
        NotificationStore.remove(context, id)
        Notifier.post(context, pending)
    }
}
