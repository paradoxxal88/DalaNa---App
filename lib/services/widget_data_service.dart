import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../models/checklist.dart';
import '../models/model_utils.dart';
import '../models/reminder_settings.dart';
import 'checklist_service.dart';
import 'reminder_service.dart';

/// Builds and caches the checklist projection consumed by the Android widget.
///
/// Cached widget data is disposable. SQLite remains the single source of truth,
/// and this service only performs read-only checklist projections.
class WidgetDataService {
  WidgetDataService._();

  static final WidgetDataService instance = WidgetDataService._();

  static const int schemaVersion = 1;
  static const int forecastDays = 8;
  static const String widgetDataKey = 'dalana_widget_data';
  static const String transitionDateKey = 'dalana_widget_transition_date';
  static const String androidWidgetProviderName = 'DalanaWidgetProvider';

  static const List<String> _weekdayLabels = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  Future<DayChecklist> Function(DateTime date) _loadChecklist =
      ChecklistService.instance.getDayChecklistForDisplay;
  Future<ReminderSettings> Function() _loadReminderSettings =
      ReminderService.instance.getSettings;
  Future<String?> Function(String key) _readWidgetData = _readFromHomeWidget;
  Future<bool?> Function(String key, String json) _saveWidgetData =
      _saveToHomeWidget;
  Future<bool?> Function() _updateWidget = _updateHomeWidget;
  Future<bool?> Function(List<DateTime> times) _scheduleUpdates =
      _scheduleHomeWidgetUpdates;
  DateTime Function() _now = DateTime.now;
  Future<bool>? _inFlightCache;
  bool _rerunRequested = false;

  @visibleForTesting
  void configureForTesting({
    Future<DayChecklist> Function(DateTime date)? checklistLoader,
    Future<ReminderSettings> Function()? reminderSettingsLoader,
    Future<String?> Function(String key)? readWidgetData,
    Future<bool?> Function(String key, String json)? saveWidgetData,
    Future<bool?> Function()? updateWidget,
    Future<bool?> Function(List<DateTime> times)? scheduleUpdates,
    DateTime Function()? now,
  }) {
    _loadChecklist = checklistLoader ?? _loadChecklist;
    _loadReminderSettings = reminderSettingsLoader ?? _loadReminderSettings;
    _readWidgetData = readWidgetData ?? _readWidgetData;
    _saveWidgetData = saveWidgetData ?? _saveWidgetData;
    _updateWidget = updateWidget ?? _updateWidget;
    _scheduleUpdates = scheduleUpdates ?? _scheduleUpdates;
    _now = now ?? _now;
  }

  @visibleForTesting
  void resetForTesting() {
    _loadChecklist = ChecklistService.instance.getDayChecklistForDisplay;
    _loadReminderSettings = ReminderService.instance.getSettings;
    _readWidgetData = _readFromHomeWidget;
    _saveWidgetData = _saveToHomeWidget;
    _updateWidget = _updateHomeWidget;
    _scheduleUpdates = _scheduleHomeWidgetUpdates;
    _now = DateTime.now;
    _inFlightCache = null;
    _rerunRequested = false;
  }

  /// Builds widget data for today and the following seven local days.
  ///
  /// Includes the configured night-before time and a Dart-computed
  /// `selectedDate` so the native widget can switch between today and tomorrow
  /// without duplicating checklist business logic.
  Future<Map<String, Object?>> buildPayload({DateTime? referenceDate}) async {
    final now = _now();
    final baseDate = dateOnly(referenceDate ?? now);
    final settings = await _loadReminderSettingsSafe();
    final dates = <Map<String, Object?>>[];

    for (var offset = 0; offset < forecastDays; offset++) {
      // Calendar arithmetic keeps each entry on the requested local date
      // across daylight-saving transitions.
      final date = DateTime(
        baseDate.year,
        baseDate.month,
        baseDate.day + offset,
      );
      final checklist = await _loadChecklist(date);
      dates.add(_serializeDay(date, checklist));
    }

    final todayKey = dateOnlyString(baseDate);
    final storedTransitionDate = await _readTransitionDateSafe();
    final nightBefore = DateTime(
      baseDate.year,
      baseDate.month,
      baseDate.day,
      settings.nightBeforeTime.hour,
      settings.nightBeforeTime.minute,
    );
    final transitionReachedByTime = !now.isBefore(nightBefore);
    final transitionActiveForToday =
        storedTransitionDate == todayKey || transitionReachedByTime;

    final selectedDate = _computeSelectedDate(
      now: now,
      baseDate: baseDate,
      nightBeforeTime: settings.nightBeforeTime,
      dates: dates,
      transitionActiveForToday: transitionActiveForToday,
    );

    // Persist marker when the transition is actually reached by time so a later
    // settings change (moving night-before later) cannot reverse it for this date.
    if (transitionReachedByTime && storedTransitionDate != todayKey) {
      await _saveTransitionDateSafe(todayKey);
    }

    return {
      'schemaVersion': schemaVersion,
      'generatedAt': now.toUtc().toIso8601String(),
      'nightBeforeTime': {
        'hour': settings.nightBeforeTime.hour,
        'minute': settings.nightBeforeTime.minute,
      },
      'selectedDate': dateOnlyString(selectedDate),
      'dates': dates,
    };
  }

  /// Serializes and saves the widget payload.
  ///
  /// Returns false when the payload could not be built or saved. A widget
  /// refresh failure is logged but does not fail the cache write, because the
  /// cached data can still be consumed by the next widget update.
  Future<bool> cacheWidgetData({DateTime? referenceDate}) async {
    final inFlight = _inFlightCache;
    if (inFlight != null) {
      _rerunRequested = true;
      return inFlight;
    }

    final future = _runCacheLoop(referenceDate: referenceDate);
    _inFlightCache = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightCache, future)) {
        _inFlightCache = null;
        _rerunRequested = false;
      }
    }
  }

  Future<bool> _runCacheLoop({DateTime? referenceDate}) async {
    var result = await _cacheWidgetDataInternal(referenceDate: referenceDate);
    // If mutations happened while we were building/caching, rebuild once more
    // so the latest DB state is reflected.
    while (_rerunRequested) {
      _rerunRequested = false;
      result = await _cacheWidgetDataInternal(referenceDate: referenceDate);
    }
    return result;
  }

  Future<bool> _cacheWidgetDataInternal({DateTime? referenceDate}) async {
    try {
      final payload = await buildPayload(referenceDate: referenceDate);
      final encoded = jsonEncode(payload);
      final saved = await _saveWidgetData(widgetDataKey, encoded);

      if (saved == false) {
        debugPrint('WidgetDataService: widget data was not saved.');
        return false;
      }

      await _refreshWidgetAfterSave();
      await _scheduleMidnightRefresh(referenceDate: referenceDate);
      return true;
    } catch (error, stackTrace) {
      debugPrint('WidgetDataService: failed to cache widget data: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<void> _refreshWidgetAfterSave() async {
    try {
      final updated = await _updateWidget();
      if (updated == false) {
        debugPrint('WidgetDataService: widget refresh was not acknowledged.');
      }
    } catch (error, stackTrace) {
      debugPrint('WidgetDataService: widget refresh failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _scheduleMidnightRefresh({DateTime? referenceDate}) async {
    try {
      final now = _now();
      final base = dateOnly(referenceDate ?? now);
      final settings = await _loadReminderSettingsSafe();
      final nextMidnight = DateTime(base.year, base.month, base.day + 1);
      final todayNightBefore = DateTime(
        base.year,
        base.month,
        base.day,
        settings.nightBeforeTime.hour,
        settings.nightBeforeTime.minute,
      );
      final nextNightBefore = todayNightBefore.isAfter(now)
          ? todayNightBefore
          : DateTime(
              base.year,
              base.month,
              base.day + 1,
              settings.nightBeforeTime.hour,
              settings.nightBeforeTime.minute,
            );

      final times = <DateTime>[nextMidnight];
      if (!times.any((t) => t.isAtSameMomentAs(nextNightBefore))) {
        times.add(nextNightBefore);
      }

      final scheduled = await _scheduleUpdates(times);
      if (scheduled == false) {
        debugPrint('WidgetDataService: widget refresh schedule was not acknowledged.');
      }
    } catch (error, stackTrace) {
      debugPrint('WidgetDataService: failed to schedule widget refresh: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<ReminderSettings> _loadReminderSettingsSafe() async {
    try {
      return await _loadReminderSettings();
    } catch (error, stackTrace) {
      debugPrint('WidgetDataService: failed to load reminder settings: $error');
      debugPrintStack(stackTrace: stackTrace);
      return const ReminderSettings();
    }
  }

  Future<String?> _readTransitionDateSafe() async {
    try {
      return await _readWidgetData(transitionDateKey);
    } catch (error, stackTrace) {
      debugPrint('WidgetDataService: failed to read transition marker: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }

  Future<void> _saveTransitionDateSafe(String date) async {
    try {
      await _saveWidgetData(transitionDateKey, date);
    } catch (error, stackTrace) {
      debugPrint('WidgetDataService: failed to save transition marker: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  DateTime _computeSelectedDate({
    required DateTime now,
    required DateTime baseDate,
    required ReminderTime nightBeforeTime,
    required List<Map<String, Object?>> dates,
    required bool transitionActiveForToday,
  }) {
    final today = dateOnly(baseDate);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);

    // Sunday displays Monday's checklist.
    if (today.weekday == DateTime.sunday) {
      return tomorrow;
    }

    // Once the night-before transition has occurred for this local date, keep
    // showing tomorrow for the rest of that date (even if settings change later).
    if (transitionActiveForToday) {
      return tomorrow;
    }

    final nightBefore = DateTime(
      today.year,
      today.month,
      today.day,
      nightBeforeTime.hour,
      nightBeforeTime.minute,
    );

    // At/after configured night-before time, show tomorrow for the rest of the day.
    if (!now.isBefore(nightBefore)) {
      return tomorrow;
    }

    // Before night-before time: show today only when it has unchecked items.
    final todayKey = dateOnlyString(today);
    final todayEntry = dates.cast<Map<String, Object?>?>().firstWhere(
          (entry) => entry?['date'] == todayKey,
          orElse: () => null,
        );
    final remainingCount = (todayEntry?['remainingCount'] as num?)?.toInt() ?? 0;
    final hasChecklist = todayEntry?['hasChecklist'] == true;

    if (hasChecklist && remainingCount > 0) {
      return today;
    }

    // Completed, empty, or missing today checklist -> show tomorrow.
    return tomorrow;
  }

  Map<String, Object?> _serializeDay(DateTime date, DayChecklist checklist) {
    final weekday = date.weekday;

    return {
      'date': dateOnlyString(date),
      'weekday': weekday,
      'weekdayLabel': _weekdayLabels[weekday - 1],
      'isSunday': weekday == DateTime.sunday,
      'hasChecklist': checklist.checklist != null,
      'totalCount': checklist.items.length,
      'completedCount': checklist.completedCount,
      'remainingCount': checklist.remainingCount,
      'items': checklist.items
          .map(
            (entry) => {
              'name': entry.item.name,
              'category': entry.item.category,
              'isCompleted': entry.isCompleted,
              'position': entry.item.position,
            },
          )
          .toList(),
    };
  }

  static Future<String?> _readFromHomeWidget(String key) {
    return HomeWidget.getWidgetData<String>(key);
  }

  static Future<bool?> _saveToHomeWidget(String key, String json) {
    return HomeWidget.saveWidgetData<String>(key, json);
  }

  static Future<bool?> _updateHomeWidget() {
    return HomeWidget.updateWidget(androidName: androidWidgetProviderName);
  }

  static Future<bool?> _scheduleHomeWidgetUpdates(List<DateTime> times) {
    return HomeWidget.scheduleWidgetUpdates(
      times,
      androidName: androidWidgetProviderName,
    );
  }
}
