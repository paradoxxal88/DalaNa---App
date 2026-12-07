package com.example.dalana_app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

class DalanaWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.dalana_widget)
            bindLaunchIntent(context, views)

            try {
                renderWidget(context, views, widgetData)
            } catch (_: Exception) {
                renderFallback(views, "Open DalaNa to load tomorrow's checklist.")
            }

            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun bindLaunchIntent(context: Context, views: RemoteViews) {
        val pendingIntent = HomeWidgetLaunchIntent.getActivity(
            context,
            MainActivity::class.java,
            Uri.parse(TOMORROW_WIDGET_URI),
        )
        views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
    }

    private fun renderWidget(
        context: Context,
        views: RemoteViews,
        widgetData: SharedPreferences,
    ) {
        val rawJson = widgetData.getString(WIDGET_DATA_KEY, null)
        if (rawJson.isNullOrBlank()) {
            renderFallback(views, "Open DalaNa to load tomorrow's checklist.")
            return
        }

        val payload = runCatching { JSONObject(rawJson) }.getOrNull()
        val dates = payload?.optJSONArray("dates")
        val entry = selectTomorrowEntry(dates)
        if (entry == null) {
            renderFallback(views, "Open DalaNa to load tomorrow's checklist.")
            return
        }

        val dateText = formatDate(entry.optString("date"))
        val weekdayLabel = entry.optString("weekdayLabel").ifBlank { "Tomorrow" }
        val hasChecklist = entry.optBoolean("hasChecklist", false)
        val totalCount = entry.optInt("totalCount", 0)
        val completedCount = entry.optInt("completedCount", 0)
        val remainingCount = entry.optInt("remainingCount", totalCount - completedCount)
        val items = entry.optJSONArray("items") ?: JSONArray()

        views.setTextViewText(R.id.widget_subtitle, "Tomorrow")
        views.setTextViewText(R.id.widget_day, "$weekdayLabel, $dateText")
        views.setTextViewText(
            R.id.widget_counts,
            if (hasChecklist) {
                "$completedCount done • $remainingCount left"
            } else {
                "No checklist scheduled"
            },
        )

        clearItems(views)

        if (!hasChecklist) {
            showEmptyState(views, "No checklist for tomorrow.")
            return
        }

        if (items.length() == 0 || totalCount == 0) {
            showEmptyState(views, "Checklist is empty for tomorrow.")
            return
        }

        renderItems(views, items)
    }

    private fun renderItems(views: RemoteViews, items: JSONArray) {
        views.setViewVisibility(R.id.widget_empty, View.GONE)

        val itemViews = intArrayOf(
            R.id.widget_item_1,
            R.id.widget_item_2,
            R.id.widget_item_3,
            R.id.widget_item_4,
            R.id.widget_item_5,
        )

        val visibleCount = minOf(items.length(), itemViews.size)
        for (index in 0 until visibleCount) {
            val item = items.optJSONObject(index) ?: continue
            val name = item.optString("name").ifBlank { "Untitled item" }
            val isCompleted = item.optBoolean("isCompleted", false)
            val prefix = if (isCompleted) "☑" else "☐"
            views.setTextViewText(itemViews[index], "$prefix $name")
            views.setTextColor(
                itemViews[index],
                if (isCompleted) COLOR_COMPLETED_TEXT else COLOR_TEXT,
            )
            views.setViewVisibility(itemViews[index], View.VISIBLE)
        }

        val remaining = items.length() - visibleCount
        if (remaining > 0) {
            views.setTextViewText(R.id.widget_more, "+$remaining more")
            views.setViewVisibility(R.id.widget_more, View.VISIBLE)
        } else {
            views.setViewVisibility(R.id.widget_more, View.GONE)
        }
    }

    private fun renderFallback(views: RemoteViews, message: String) {
        views.setTextViewText(R.id.widget_subtitle, "Tomorrow")
        views.setTextViewText(R.id.widget_day, "DalaNa checklist")
        views.setTextViewText(R.id.widget_counts, "Open app to refresh")
        clearItems(views)
        showEmptyState(views, message)
    }

    private fun showEmptyState(views: RemoteViews, message: String) {
        views.setTextViewText(R.id.widget_empty, message)
        views.setViewVisibility(R.id.widget_empty, View.VISIBLE)
        views.setViewVisibility(R.id.widget_more, View.GONE)
    }

    private fun clearItems(views: RemoteViews) {
        val itemViews = intArrayOf(
            R.id.widget_item_1,
            R.id.widget_item_2,
            R.id.widget_item_3,
            R.id.widget_item_4,
            R.id.widget_item_5,
        )
        itemViews.forEach { viewId ->
            views.setTextViewText(viewId, "")
            views.setTextColor(viewId, COLOR_TEXT)
            views.setViewVisibility(viewId, View.GONE)
        }
        views.setViewVisibility(R.id.widget_more, View.GONE)
        views.setViewVisibility(R.id.widget_empty, View.GONE)
    }

    private fun selectTomorrowEntry(dates: JSONArray?): JSONObject? {
        if (dates == null || dates.length() == 0) return null

        val tomorrow = LocalDate.now().plusDays(1).toString()
        for (index in 0 until dates.length()) {
            val entry = dates.optJSONObject(index) ?: continue
            if (entry.optString("date") == tomorrow) {
                return entry
            }
        }

        // Fallback for legacy/unexpected payloads.
        return dates.optJSONObject(0)
    }

    private fun formatDate(rawDate: String): String {
        return runCatching {
            val date = LocalDate.parse(rawDate, DateTimeFormatter.ISO_LOCAL_DATE)
            date.format(DISPLAY_DATE_FORMAT)
        }.getOrElse {
            rawDate.ifBlank { "Upcoming day" }
        }
    }

    companion object {
        private const val WIDGET_DATA_KEY = "dalana_widget_data"
        private const val TOMORROW_WIDGET_URI = "dalana://widget/tomorrow"
        private const val COLOR_TEXT = 0xFF38382D.toInt()
        private const val COLOR_COMPLETED_TEXT = 0xFF706F5F.toInt()

        private val DISPLAY_DATE_FORMAT: DateTimeFormatter =
            DateTimeFormatter.ofPattern("MMM d, yyyy", Locale.getDefault())
    }
}
