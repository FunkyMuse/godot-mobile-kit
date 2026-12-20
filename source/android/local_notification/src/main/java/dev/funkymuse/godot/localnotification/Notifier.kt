package dev.funkymuse.godot.localnotification

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

/**
 * Arms alarms and posts notifications. Shared by the plugin (game running) and the two
 * receivers (often a cold process, the game not running at all).
 */
internal object Notifier {

    private const val TAG = "GodotLocalNotification"

    const val ACTION_FIRE = "dev.funkymuse.godot.localnotification.FIRE"
    const val EXTRA_ID = "id"

    /** Every notification this kit posts carries this tag, so clearing ours never touches others. */
    const val NOTIFY_TAG = "godot_kit_notification"

    private const val CHANNEL_ID = "godot_kit_reminders"
    private const val DEFAULT_CHANNEL_NAME = "Reminders"

    fun arm(context: Context, pending: PendingNotification) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val intent = fireIntent(context, pending.id, create = true) ?: return
        // Inexact on purpose: a reminder a few minutes late is fine, and an exact alarm
        // needs SCHEDULE_EXACT_ALARM, which Play reviews and users can revoke.
        // ...AllowWhileIdle so Doze does not hold it until the phone next wakes.
        runCatching {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, pending.atMillis, intent)
        }.onFailure { Log.e(TAG, "could not arm notification ${pending.id}", it) }
    }

    fun disarm(context: Context, id: Int) {
        val intent = fireIntent(context, id, create = false) ?: return
        context.getSystemService(AlarmManager::class.java)?.cancel(intent)
        intent.cancel()
    }

    private fun fireIntent(context: Context, id: Int, create: Boolean): PendingIntent? {
        val intent = Intent(context, NotificationReceiver::class.java)
            .setAction(ACTION_FIRE)
            .putExtra(EXTRA_ID, id)
        val mode = if (create) PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_NO_CREATE
        // The request code is the id: extras are not part of a PendingIntent's identity,
        // so two ids sharing one code would overwrite each other's alarm.
        return PendingIntent.getBroadcast(context, id, intent, mode or PendingIntent.FLAG_IMMUTABLE)
    }

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val name = NotificationStore.channelName(context) ?: DEFAULT_CHANNEL_NAME
        // Re-creating an existing channel only updates its name and description (the
        // user's own sound/importance choices stay), which is how a language change lands.
        val channel = NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_DEFAULT)
        NotificationStore.channelDescription(context)?.let { channel.description = it }
        manager.createNotificationChannel(channel)
    }

    fun post(context: Context, pending: PendingNotification) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        // Switched off (or, on Android 13+, never granted): posting would be dropped anyway.
        if (!manager.areNotificationsEnabled()) return
        ensureChannel(context)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(R.drawable.godot_kit_notification)
            .setContentTitle(pending.title)
            .setContentText(pending.body)
            .setStyle(Notification.BigTextStyle().bigText(pending.body))
            .setAutoCancel(true)
        openAppIntent(context, pending.id)?.let { builder.setContentIntent(it) }

        runCatching { manager.notify(NOTIFY_TAG, pending.id, builder.build()) }
            .onFailure { Log.e(TAG, "could not post notification ${pending.id}", it) }
    }

    /** Tapping the notification opens the game (or brings it back to the front). */
    private fun openAppIntent(context: Context, id: Int): PendingIntent? {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        return PendingIntent.getActivity(
            context, id, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Clears this kit's delivered notifications from the shade; others' are left alone. */
    fun clearDelivered(context: Context, id: Int? = null) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (id != null) {
            manager.cancel(NOTIFY_TAG, id)
            return
        }
        runCatching {
            manager.activeNotifications
                .filter { it.tag == NOTIFY_TAG }
                .forEach { manager.cancel(NOTIFY_TAG, it.id) }
        }
    }
}
