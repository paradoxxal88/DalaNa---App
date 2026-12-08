import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/checklist_item.dart';
import '../models/model_utils.dart';
import '../models/reminder_settings.dart';
import 'checklist_service.dart';
import 'notification_service.dart';

class ReminderSlot {
  const ReminderSlot({
    required this.slotIndex,
    required this.scheduledAt,
    required this.title,
    required this.body,
  });

  final int slotIndex;
  final DateTime scheduledAt;
  final String title;
  final String body;
}

class ReminderService {
  ReminderService._();

  static final ReminderService instance = ReminderService._();

  static const String prefsKey = 'reminder_settings_v1';
  static const int nightBeforeSlot = 0;
  static const int morningSlot = 1;
  static const int strongSlotStart = 2;
  static const int strongSlotCount = ReminderSettings.maxStrongFollowUps;
  static const int dayEndHour = 21;
  static const int dayEndMinute = 0;

  NotificationService _notificationService = NotificationService.instance;
  Future<SharedPreferences> Function() _prefsFactory =
      SharedPreferences.getInstance;
  DateTime Function() _now = DateTime.now;
  Future<List<ChecklistItem>> Function(int weekday)? _itemsForWeekday;
  Future<bool> Function(DateTime date)? _isCompleteForDate;

  ReminderSettings? _cachedSettings;
  Future<void>? _reconciling;

  /// Optional hook invoked after reminder settings are saved successfully.
  /// Used by the widget layer to refresh cached data/schedules.
  Future<void> Function()? onSettingsChanged;

  @visibleForTesting
  void configureForTesting({
    NotificationService? notificationService,
    Future<SharedPreferences> Function()? prefsFactory,
    DateTime Function()? now,
    Future<List<ChecklistItem>> Function(int weekday)? itemsForWeekday,
    Future<bool> Function(DateTime date)? isCompleteForDate,
  }) {
    _notificationService = notificationService ?? _notificationService;
    _prefsFactory = prefsFactory ?? _prefsFactory;
    _now = now ?? _now;
    _itemsForWeekday = itemsForWeekday;
    _isCompleteForDate = isCompleteForDate;
    _cachedSettings = null;
  }

  @visibleForTesting
  void resetForTesting() {
    _notificationService = NotificationService.instance;
    _prefsFactory = SharedPreferences.getInstance;
    _now = DateTime.now;
    _itemsForWeekday = null;
    _isCompleteForDate = null;
    _cachedSettings = null;
    _reconciling = null;
    onSettingsChanged = null;
    _reconciling = null;
  }

  Future<ReminderSettings> getSettings() async {
    final cached = _cachedSettings;
    if (cached != null) return cached;
    final prefs = await _prefsFactory();
    final raw = prefs.getString(prefsKey);
    if (raw == null) {
      const defaults = ReminderSettings();
      _cachedSettings = defaults;
      return defaults;
    }
    try {
      final settings = ReminderSettings.decode(raw);
      _cachedSettings = settings;
      return settings;
    } catch (_) {
      const defaults = ReminderSettings();
      _cachedSettings = defaults;
      return defaults;
    }
  }

  Future<void> saveSettings(ReminderSettings settings) async {
    final prefs = await _prefsFactory();
    await prefs.setString(prefsKey, settings.encode());
    _cachedSettings = settings;
    await reconcile();
    await _notifySettingsChanged();
  }

  Future<void> _notifySettingsChanged() async {
    final hook = onSettingsChanged;
    if (hook == null) return;
    try {
      await hook();
    } catch (e, st) {
      debugPrint('ReminderService: settings-changed hook failed: $e');
      debugPrintStack(stackTrace: st);
    }
  }

  Future<void> init() async {
    await _notificationService.init();
    await reconcile();
  }

  Future<void> reconcile() {
    return _reconciling ??= _reconcile().whenComplete(() {
      _reconciling = null;
    });
  }

  Future<void> _reconcile() async {
    final settings = await getSettings();
    final now = _now();
    final today = dateOnly(now);

    // Cancel managed IDs in the reconciliation window to avoid duplicates/stale entries.
    for (var offset = -1; offset <= 7; offset++) {
      final date = today.add(Duration(days: offset));
      await _notificationService.cancelIds(notificationIdsForDate(date));
    }

    if (!settings.enabled) return;

    for (var offset = 0; offset <= 7; offset++) {
      final targetDate = today.add(Duration(days: offset));
      await _scheduleForDate(targetDate, settings, now);
    }
  }

  Future<void> onChecklistCompletedChange(DateTime date) async {
    final day = dateOnly(date);
    final settings = await getSettings();
    final now = _now();
    if (!settings.enabled) {
      await _notificationService.cancelIds(notificationIdsForDate(day));
      return;
    }

    final complete = await _isComplete(day);
    if (complete) {
      await _notificationService.cancelIds(notificationIdsForDate(day));
      return;
    }

    // Item unchecked via Undo: restore only still-eligible reminders.
    await _notificationService.cancelIds(notificationIdsForDate(day));
    await _scheduleForDate(day, settings, now);
  }

  Future<void> _scheduleForDate(
    DateTime targetDate,
    ReminderSettings settings,
    DateTime now,
  ) async {
    final day = dateOnly(targetDate);
    if (day.weekday == DateTime.sunday) return;
    if (day.isBefore(dateOnly(now))) return;

    final items = await _getItemsForWeekday(day.weekday);
    if (items.isEmpty) return;
    if (await _isComplete(day)) return;

    final slots = computeSlots(targetDate: day, settings: settings);
    for (final slot in slots) {
      if (!slot.scheduledAt.isAfter(now)) continue;
      if (slot.scheduledAt.year != day.year ||
          slot.scheduledAt.month != day.month ||
          slot.scheduledAt.day != day.day) {
        // night-before slot is on previous day - allowed
      }
      if (_isBeyondDayEnd(day, slot)) continue;

      await _notificationService.schedule(
        id: notificationIdFor(day, slot.slotIndex),
        title: slot.title,
        body: slot.body,
        scheduledLocal: slot.scheduledAt,
        alarmStyle: settings.alarmStyle,
      );
    }
  }

  bool _isBeyondDayEnd(DateTime targetDate, ReminderSlot slot) {
    // Only constrain slots that fire on the checklist day itself.
    final day = dateOnly(targetDate);
    final slotDay = dateOnly(slot.scheduledAt);
    if (slotDay != day) return false;
    final cutoff = DateTime(day.year, day.month, day.day, dayEndHour, dayEndMinute);
    return slot.scheduledAt.isAfter(cutoff);
  }

  List<ReminderSlot> computeSlots({
    required DateTime targetDate,
    required ReminderSettings settings,
  }) {
    final day = dateOnly(targetDate);
    final dayLabel = _weekdayLabel(day.weekday);
    final slots = <ReminderSlot>[];

    final nightBefore = DateTime(
      day.year,
      day.month,
      day.day - 1,
      settings.nightBeforeTime.hour,
      settings.nightBeforeTime.minute,
    );
    slots.add(ReminderSlot(
      slotIndex: nightBeforeSlot,
      scheduledAt: nightBefore,
      title: 'Prepare for $dayLabel',
      body: 'Check your DalaNa checklist before tomorrow.',
    ));

    if (settings.mode == ReminderMode.gentle) return slots;

    final morning = DateTime(
      day.year,
      day.month,
      day.day,
      settings.morningTime.hour,
      settings.morningTime.minute,
    );
    slots.add(ReminderSlot(
      slotIndex: morningSlot,
      scheduledAt: morning,
      title: '$dayLabel checklist reminder',
      body: 'Don\'t forget to pack your essentials today.',
    ));

    if (settings.mode != ReminderMode.strong) return slots;

    final cutoff = DateTime(day.year, day.month, day.day, dayEndHour, dayEndMinute);
    for (var i = 0; i < strongSlotCount; i++) {
      final followUp = morning.add(
        Duration(minutes: settings.strongFollowUpIntervalMinutes * (i + 1)),
      );
      if (followUp.isAfter(cutoff)) continue;
      if (dateOnly(followUp) != day) continue;
      slots.add(ReminderSlot(
        slotIndex: strongSlotStart + i,
        scheduledAt: followUp,
        title: 'Unchecked items remaining',
        body: 'You still have items to pack for $dayLabel. Open DalaNa to review them.',
      ));
    }

    return slots;
  }

  static int notificationIdFor(DateTime date, int slotIndex) {
    final d = dateOnly(date);
    final dateInt = d.year * 10000 + d.month * 100 + d.day;
    return dateInt * 10 + slotIndex;
  }

  static List<int> notificationIdsForDate(DateTime date) {
    return List<int>.generate(
      2 + strongSlotCount, // night-before + morning + 3 follow-ups
      (i) => notificationIdFor(date, i),
    );
  }

  Future<List<ChecklistItem>> _getItemsForWeekday(int weekday) async {
    final override = _itemsForWeekday;
    if (override != null) return override(weekday);
    final checklist = await ChecklistService.instance.getChecklistForWeekday(weekday);
    if (checklist == null) return const <ChecklistItem>[];
    return ChecklistService.instance.getChecklistItems(checklist.id);
  }

  Future<bool> _isComplete(DateTime date) async {
    final override = _isCompleteForDate;
    if (override != null) return override(date);
    final dayChecklist = await ChecklistService.instance.getDayChecklist(date);
    if (dayChecklist.items.isEmpty) return false;
    return dayChecklist.items.every((item) => item.isCompleted);
  }

  String _weekdayLabel(int weekday) {
    const labels = {
      DateTime.monday: 'Monday',
      DateTime.tuesday: 'Tuesday',
      DateTime.wednesday: 'Wednesday',
      DateTime.thursday: 'Thursday',
      DateTime.friday: 'Friday',
      DateTime.saturday: 'Saturday',
      DateTime.sunday: 'Sunday',
    };
    return labels[weekday] ?? 'Checklist day';
  }
}
