import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../models/checklist.dart';
import '../models/model_utils.dart';
import 'checklist_service.dart';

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
    Future<bool?> Function(String key, String json)? saveWidgetData,
    Future<bool?> Function()? updateWidget,
    Future<bool?> Function(List<DateTime> times)? scheduleUpdates,
    DateTime Function()? now,
  }) {
    _loadChecklist = checklistLoader ?? _loadChecklist;
    _saveWidgetData = saveWidgetData ?? _saveWidgetData;
    _updateWidget = updateWidget ?? _updateWidget;
    _scheduleUpdates = scheduleUpdates ?? _scheduleUpdates;
    _now = now ?? _now;
  }

  @visibleForTesting
  void resetForTesting() {
    _loadChecklist = ChecklistService.instance.getDayChecklistForDisplay;
    _saveWidgetData = _saveToHomeWidget;
    _updateWidget = _updateHomeWidget;
    _scheduleUpdates = _scheduleHomeWidgetUpdates;
    _now = DateTime.now;
    _inFlightCache = null;
    _rerunRequested = false;
  }

  /// Builds widget data for tomorrow and the following seven local days.
  Future<Map<String, Object?>> buildPayload({DateTime? referenceDate}) async {
    final now = _now();
    final baseDate = dateOnly(referenceDate ?? now);
    final dates = <Map<String, Object?>>[];

    for (var offset = 1; offset <= forecastDays; offset++) {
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

    return {
      'schemaVersion': schemaVersion,
      'generatedAt': now.toUtc().toIso8601String(),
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
      final base = dateOnly(referenceDate ?? _now());
      final nextMidnight = DateTime(base.year, base.month, base.day + 1);
      final scheduled = await _scheduleUpdates([nextMidnight]);
      if (scheduled == false) {
        debugPrint('WidgetDataService: midnight widget refresh was not scheduled.');
      }
    } catch (error, stackTrace) {
      debugPrint('WidgetDataService: failed to schedule midnight refresh: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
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
