package com.threshold.threshold_mobile

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager

/**
 * The end of a session, on time. An exact alarm, so it fires even when the
 * process is long gone and the phone is dozing; the check-in then opens
 * over whatever app is in front. With the screen dark it does nothing: the
 * next unlock routes through the ritual path, and the Dart side settles the
 * session and opens the check-in first.
 */
object CheckinAlarm {

    private const val REQUEST = 7101

    fun schedule(context: Context, atMs: Long) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = pendingIntent(context)
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            alarms.canScheduleExactAlarms()
        if (exact) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)
        } else {
            // shortcut: without the exact grant Android may fire this late,
            // and the check-in still opens on the next app open or unlock.
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)
        }
    }

    fun cancel(context: Context) {
        context.getSystemService(AlarmManager::class.java)
            ?.cancel(pendingIntent(context))
    }

    private fun pendingIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            REQUEST,
            Intent(context, CheckinAlarmReceiver::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
}

class CheckinAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val power = context.getSystemService(PowerManager::class.java)
        if (power?.isInteractive != true) return
        val open = Intent(context, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            putExtra(UnlockService.ROUTE_EXTRA, "checkin")
        }
        runCatching { context.startActivity(open) }
    }
}
