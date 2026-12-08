package com.example.dalana_app

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent

/**
 * Triggers a widget redraw when the device time/timezone changes so the native
 * provider can re-evaluate "today/tomorrow" using current local time.
 *
 * This does not recompute Dart-scheduled absolute alarm instants; the next app
 * open/resume/settings change/mutation refresh reschedules local wall-clock times.
 */
class TimezoneChangeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (
            action != Intent.ACTION_TIME_CHANGED &&
            action != Intent.ACTION_TIMEZONE_CHANGED &&
            action != Intent.ACTION_DATE_CHANGED
        ) {
            return
        }

        val manager = AppWidgetManager.getInstance(context.applicationContext)
        val ids = manager.getAppWidgetIds(
            ComponentName(context.applicationContext, DalanaWidgetProvider::class.java),
        )
        if (ids.isEmpty()) return

        val updateIntent = Intent(context.applicationContext, DalanaWidgetProvider::class.java).apply {
            this.action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        }
        context.sendBroadcast(updateIntent)
    }
}
