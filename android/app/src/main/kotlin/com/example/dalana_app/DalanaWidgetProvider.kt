package com.example.dalana_app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

class DalanaWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val options = appWidgetManager.getAppWidgetOptions(widgetId)
            updateWidget(context, appWidgetManager, widgetId, widgetData, options)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val widgetData = context.getSharedPreferences(
            "HomeWidgetPreferences",
            Context.MODE_PRIVATE,
        )
        updateWidget(context, appWidgetManager, appWidgetId, widgetData, newOptions)
    }

    private fun updateWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        widgetId: Int,
        widgetData: SharedPreferences,
        options: Bundle?,
    ) {
        val views = RemoteViews(context.packageName, R.layout.dalana_widget)
        bindLaunchIntent(context, views)
        bindBrand(context, views, options)

        try {
            renderWidget(views, widgetData, options)
        } catch (_: Exception) {
            renderFallback(views, "Open DalaNa to load tomorrow's checklist.", options)
        }

        appWidgetManager.updateAppWidget(widgetId, views)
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
        views: RemoteViews,
        widgetData: SharedPreferences,
        options: Bundle?,
    ) {
        val rawJson = widgetData.getString(WIDGET_DATA_KEY, null)
        if (rawJson.isNullOrBlank()) {
            renderFallback(views, "Open DalaNa to load tomorrow's checklist.", options)
            return
        }

        val payload = runCatching { JSONObject(rawJson) }.getOrNull()
        val dates = payload?.optJSONArray("dates")
        val entry = selectTomorrowEntry(dates)
        if (entry == null) {
            renderFallback(views, "Open DalaNa to load tomorrow's checklist.", options)
            return
        }

        val dateText = formatDate(entry.optString("date"))
        val weekdayLabel = entry.optString("weekdayLabel").ifBlank { "Tomorrow" }
        val hasChecklist = entry.optBoolean("hasChecklist", false)
        val totalCount = entry.optInt("totalCount", 0)
        val completedCount = entry.optInt("completedCount", 0)
        val remainingCount = entry.optInt("remainingCount", totalCount - completedCount)
        val items = entry.optJSONArray("items") ?: JSONArray()

        applySizing(views, options, items.length())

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

        renderItems(views, items, visibleItemCount(options, items.length()))
    }

    private fun renderItems(views: RemoteViews, items: JSONArray, maxVisible: Int) {
        views.setViewVisibility(R.id.widget_empty, View.GONE)

        val itemViews = itemViewIds()
        val visibleCount = minOf(items.length(), maxVisible, itemViews.size)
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

    private fun renderFallback(views: RemoteViews, message: String, options: Bundle?) {
        applySizing(views, options, 0)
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
        itemViewIds().forEach { viewId ->
            views.setTextViewText(viewId, "")
            views.setTextColor(viewId, COLOR_TEXT)
            views.setViewVisibility(viewId, View.GONE)
        }
        views.setViewVisibility(R.id.widget_more, View.GONE)
        views.setViewVisibility(R.id.widget_empty, View.GONE)
    }

    private fun applySizing(views: RemoteViews, options: Bundle?, itemCount: Int) {
        val minWidth = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 180
        val minHeight = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) ?: 110
        val expanded = minWidth >= 280 || minHeight >= 220
        val compact = minWidth < 220 || minHeight < 140

        val daySize = when {
            expanded -> 24f
            compact -> 20f
            else -> 22f
        }
        val countSize = when {
            expanded -> 19f
            compact -> 16f
            else -> 18f
        }
        val itemSize = when {
            expanded -> 19f
            compact -> 16f
            else -> 18f
        }
        val moreSize = when {
            expanded -> 17f
            compact -> 14f
            else -> 16f
        }
        val emptySize = when {
            expanded -> 19f
            compact -> 16f
            else -> 18f
        }
        views.setTextViewTextSize(R.id.widget_day, TypedValue.COMPLEX_UNIT_SP, daySize)
        views.setTextViewTextSize(R.id.widget_counts, TypedValue.COMPLEX_UNIT_SP, countSize)
        views.setTextViewTextSize(R.id.widget_more, TypedValue.COMPLEX_UNIT_SP, moreSize)
        views.setTextViewTextSize(R.id.widget_empty, TypedValue.COMPLEX_UNIT_SP, emptySize)
        views.setTextViewTextSize(R.id.widget_subtitle, TypedValue.COMPLEX_UNIT_SP, if (compact) 14f else 16f)

        itemViewIds().forEach { viewId ->
            views.setTextViewTextSize(viewId, TypedValue.COMPLEX_UNIT_SP, itemSize)
        }
    }

    private fun visibleItemCount(options: Bundle?, totalItems: Int): Int {
        val minWidth = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 180
        val minHeight = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) ?: 110
        return when {
            minHeight >= 280 -> 8
            minHeight >= 220 -> 6
            minHeight >= 170 -> 5
            minHeight >= 130 -> 4
            else -> 3
        }.coerceAtMost(itemViewIds().size)
    }

    private fun bindBrand(context: Context, views: RemoteViews, options: Bundle?) {
        val minWidth = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 180
        val minHeight = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) ?: 110
        val brandSp = when {
            minWidth >= 280 || minHeight >= 220 -> 46f
            minWidth < 220 || minHeight < 140 -> 36f
            else -> 40f
        }

        val bitmap = runCatching { createBrandBitmap(context, brandSp) }.getOrNull()
        if (bitmap != null) {
            views.setImageViewBitmap(R.id.widget_brand_image, bitmap)
            views.setViewVisibility(R.id.widget_brand_image, View.VISIBLE)
        } else {
            // Rare fallback: keep space stable but avoid crash.
            views.setViewVisibility(R.id.widget_brand_image, View.INVISIBLE)
        }
    }

    private fun createBrandBitmap(context: Context, textSizeSp: Float): Bitmap {
        val typeface = runCatching {
            Typeface.createFromAsset(context.assets, "fonts/GochiHand-Regular.ttf")
        }.getOrDefault(Typeface.create("sans-serif", Typeface.BOLD))

        val textSizePx = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_SP,
            textSizeSp,
            context.resources.displayMetrics,
        )
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = COLOR_PRIMARY
            textSize = textSizePx
            this.typeface = typeface
        }

        val text = "DalaNa"
        val width = max(1, (paint.measureText(text) + 2f).roundToInt())
        val fm = paint.fontMetrics
        val height = max(1, (fm.descent - fm.ascent + 2f).roundToInt())
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawText(text, 0f, -fm.ascent, paint)
        return bitmap
    }

    private fun itemViewIds(): IntArray {
        return intArrayOf(
            R.id.widget_item_1,
            R.id.widget_item_2,
            R.id.widget_item_3,
            R.id.widget_item_4,
            R.id.widget_item_5,
            R.id.widget_item_6,
            R.id.widget_item_7,
            R.id.widget_item_8,
        )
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
        private const val COLOR_PRIMARY = 0xFF2D7DA8.toInt()

        private val DISPLAY_DATE_FORMAT: DateTimeFormatter =
            DateTimeFormatter.ofPattern("MMM d, yyyy", Locale.getDefault())
    }
}


