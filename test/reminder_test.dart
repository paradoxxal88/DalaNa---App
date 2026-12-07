import 'package:dalana_app/models/checklist_item.dart';
import 'package:dalana_app/models/reminder_settings.dart';
import 'package:dalana_app/services/notification_service.dart';
import 'package:dalana_app/services/reminder_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeNotificationService extends NotificationService {
  FakeNotificationService() : super();

  final List<ScheduledCall> scheduled = [];
  final List<int> canceled = [];
  int cancelAllCount = 0;
  bool permissionsRequested = false;

  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermissions() async {
    permissionsRequested = true;
    return true;
  }

  @override
  Future<bool> canScheduleExact() async => true;

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledLocal,
    required bool alarmStyle,
  }) async {
    scheduled.add(ScheduledCall(
      id: id,
      title: title,
      body: body,
      scheduledLocal: scheduledLocal,
      alarmStyle: alarmStyle,
    ));
  }

  @override
  Future<void> cancel(int id) async {
    canceled.add(id);
  }

  @override
  Future<void> cancelIds(Iterable<int> ids) async {
    canceled.addAll(ids);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCount++;
  }
}

class ScheduledCall {
  ScheduledCall({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledLocal,
    required this.alarmStyle,
  });

  final int id;
  final String title;
  final String body;
  final DateTime scheduledLocal;
  final bool alarmStyle;
}

ChecklistItem _item(int id) {
  final now = DateTime(2026, 1, 1);
  return ChecklistItem(
    id: id,
    checklistId: 1,
    category: 'Books',
    name: 'Item $id',
    position: id,
    userId: 'local-user',
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNotificationService fakeNotifications;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fakeNotifications = FakeNotificationService();
    ReminderService.instance.resetForTesting();
    ReminderService.instance.configureForTesting(
      notificationService: fakeNotifications,
      prefsFactory: SharedPreferences.getInstance,
      now: () => DateTime(2026, 12, 4, 12, 0), // Fri
      itemsForWeekday: (_) async => [_item(1)],
      isCompleteForDate: (_) async => false,
    );
  });

  tearDown(() {
    ReminderService.instance.resetForTesting();
  });

  group('notification IDs', () {
    test('are deterministic for date and slot', () {
      final date = DateTime(2026, 12, 7); // Mon
      expect(ReminderService.notificationIdFor(date, 0), 202612070);
      expect(ReminderService.notificationIdFor(date, 1), 202612071);
      expect(ReminderService.notificationIdFor(date, 4), 202612074);
      expect(
        ReminderService.notificationIdFor(date, 0),
        ReminderService.notificationIdFor(date, 0),
      );
    });

    test('include all managed slots for a date', () {
      final ids = ReminderService.notificationIdsForDate(DateTime(2026, 12, 7));
      expect(ids, [202612070, 202612071, 202612072, 202612073, 202612074]);
    });
  });

  group('preferences', () {
    test('defaults and round-trip through shared_preferences', () async {
      final defaults = await ReminderService.instance.getSettings();
      expect(defaults.enabled, isTrue);
      expect(defaults.mode, ReminderMode.normal);
      expect(defaults.nightBeforeTime.hour, 20);
      expect(defaults.nightBeforeTime.minute, 0);
      expect(defaults.morningTime.hour, 6);
      expect(defaults.morningTime.minute, 0);
      expect(defaults.alarmStyle, isFalse);

      const custom = ReminderSettings(
        enabled: true,
        mode: ReminderMode.strong,
        nightBeforeTime: ReminderTime(hour: 19, minute: 30),
        morningTime: ReminderTime(hour: 7, minute: 15),
        strongFollowUpIntervalMinutes: 45,
        alarmStyle: true,
      );
      await ReminderService.instance.saveSettings(custom);

      final loaded = await ReminderService.instance.getSettings();
      expect(loaded.mode, ReminderMode.strong);
      expect(loaded.nightBeforeTime.hour, 19);
      expect(loaded.nightBeforeTime.minute, 30);
      expect(loaded.morningTime.hour, 7);
      expect(loaded.morningTime.minute, 15);
      expect(loaded.strongFollowUpIntervalMinutes, 45);
      expect(loaded.alarmStyle, isTrue);
    });
  });

  group('schedule calculation', () {
    test('gentle schedules night-before only', () {
      final slots = ReminderService.instance.computeSlots(
        targetDate: DateTime(2026, 12, 7),
        settings: const ReminderSettings(mode: ReminderMode.gentle),
      );
      expect(slots.map((s) => s.slotIndex), [ReminderService.nightBeforeSlot]);
      expect(slots.first.scheduledAt, DateTime(2026, 12, 6, 20, 0));
    });

    test('normal schedules night-before and morning', () {
      final slots = ReminderService.instance.computeSlots(
        targetDate: DateTime(2026, 12, 7),
        settings: const ReminderSettings(mode: ReminderMode.normal),
      );
      expect(slots.map((s) => s.slotIndex),
          [ReminderService.nightBeforeSlot, ReminderService.morningSlot]);
    });

    test('strong schedules up to 3 follow-ups every 30 minutes', () {
      final slots = ReminderService.instance.computeSlots(
        targetDate: DateTime(2026, 12, 7),
        settings: const ReminderSettings(mode: ReminderMode.strong),
      );
      expect(slots.map((s) => s.slotIndex), [0, 1, 2, 3, 4]);
      expect(slots[2].scheduledAt, DateTime(2026, 12, 7, 6, 30));
      expect(slots[3].scheduledAt, DateTime(2026, 12, 7, 7, 0));
      expect(slots[4].scheduledAt, DateTime(2026, 12, 7, 7, 30));
    });

    test('follow-ups never scheduled beyond day end cutoff', () {
      final slots = ReminderService.instance.computeSlots(
        targetDate: DateTime(2026, 12, 7),
        settings: const ReminderSettings(
          mode: ReminderMode.strong,
          morningTime: ReminderTime(hour: 20, minute: 0),
          strongFollowUpIntervalMinutes: 30,
        ),
      );
      // morning at 20:00, follow-ups 20:30, 21:00, 21:30 - 21:30 beyond 21:00 cutoff
      expect(slots.map((s) => s.slotIndex), [0, 1, 2, 3]);
      expect(slots.last.scheduledAt, DateTime(2026, 12, 7, 21, 0));
      expect(slots.every((s) {
        final day = DateTime(2026, 12, 7);
        if (DateTime(s.scheduledAt.year, s.scheduledAt.month, s.scheduledAt.day) != day) {
          return true;
        }
        return !s.scheduledAt.isAfter(DateTime(2026, 12, 7, 21, 0));
      }), isTrue);
    });
  });

  group('reconciliation/scheduling rules', () {
    test('skips Sundays, empty checklists, past dates, and past slots', () async {
      ReminderService.instance.configureForTesting(
        notificationService: fakeNotifications,
        prefsFactory: SharedPreferences.getInstance,
        now: () => DateTime(2026, 12, 6, 21, 0), // Sun evening
        itemsForWeekday: (weekday) async =>
            weekday == DateTime.monday ? [_item(1)] : const <ChecklistItem>[],
        isCompleteForDate: (_) async => false,
      );
      await ReminderService.instance.saveSettings(
        const ReminderSettings(mode: ReminderMode.normal),
      );

      // No reminders for Sunday (Dec 6) itself. Monday (Dec 7) has items.
      final sundayIds = ReminderService.notificationIdsForDate(DateTime(2026, 12, 6));
      expect(fakeNotifications.scheduled.where((s) => sundayIds.contains(s.id)), isEmpty);

      // Monday night-before was 20:00 Dec 6, which is before now (21:00) - must not be scheduled.
      final mondayNightBeforeId = ReminderService.notificationIdFor(DateTime(2026, 12, 7), 0);
      expect(fakeNotifications.scheduled.any((s) => s.id == mondayNightBeforeId), isFalse);

      // Monday morning 06:00 Dec 7 is future - should be scheduled.
      final mondayMorningId = ReminderService.notificationIdFor(DateTime(2026, 12, 7), 1);
      expect(fakeNotifications.scheduled.any((s) => s.id == mondayMorningId), isTrue);
    });

    test('does not schedule missed reminders in a burst on reconcile', () async {
      ReminderService.instance.configureForTesting(
        notificationService: fakeNotifications,
        prefsFactory: SharedPreferences.getInstance,
        now: () => DateTime(2026, 12, 7, 12, 0), // Mon noon, morning missed
        itemsForWeekday: (_) async => [_item(1)],
        isCompleteForDate: (_) async => false,
      );
      await ReminderService.instance.saveSettings(
        const ReminderSettings(mode: ReminderMode.strong),
      );

      // All slots for today before 12:00 should not be scheduled.
      final todayIds = ReminderService.notificationIdsForDate(DateTime(2026, 12, 7));
      final todayScheduled =
          fakeNotifications.scheduled.where((s) => todayIds.contains(s.id)).toList();
      expect(todayScheduled.every((s) => s.scheduledLocal.isAfter(DateTime(2026, 12, 7, 12, 0))), isTrue);
    });
  });

  group('completion and undo', () {
    test('cancels remaining reminders when day is completed', () async {
      final date = DateTime(2026, 12, 7);
      ReminderService.instance.configureForTesting(
        notificationService: fakeNotifications,
        prefsFactory: SharedPreferences.getInstance,
        now: () => DateTime(2026, 12, 7, 5, 0),
        itemsForWeekday: (_) async => [_item(1)],
        isCompleteForDate: (d) async =>
            DateTime(d.year, d.month, d.day) == DateTime(2026, 12, 7),
      );
      await ReminderService.instance.saveSettings(
        const ReminderSettings(mode: ReminderMode.normal),
      );

      fakeNotifications.scheduled.clear();
      fakeNotifications.canceled.clear();

      await ReminderService.instance.onChecklistCompletedChange(date);

      expect(fakeNotifications.canceled,
          containsAll(ReminderService.notificationIdsForDate(date)));
      expect(fakeNotifications.scheduled.where((s) =>
          ReminderService.notificationIdsForDate(date).contains(s.id)), isEmpty);
    });

    test('undo restores only still-eligible reminders', () async {
      final date = DateTime(2026, 12, 7);
      ReminderService.instance.configureForTesting(
        notificationService: fakeNotifications,
        prefsFactory: SharedPreferences.getInstance,
        now: () => DateTime(2026, 12, 7, 6, 15), // morning passed, follow-ups still possible
        itemsForWeekday: (_) async => [_item(1)],
        isCompleteForDate: (_) async => false,
      );
      await ReminderService.instance.saveSettings(
        const ReminderSettings(mode: ReminderMode.strong),
      );
      fakeNotifications.scheduled.clear();
      fakeNotifications.canceled.clear();

      await ReminderService.instance.onChecklistCompletedChange(date);

      final ids = ReminderService.notificationIdsForDate(date);
      expect(fakeNotifications.canceled, containsAll(ids));

      final restored = fakeNotifications.scheduled.where((s) => ids.contains(s.id)).toList();
      // morning (06:00) and 06:30 follow-up are past at 06:15? 06:30 is after 06:15 => eligible
      expect(restored.any((s) => s.id == ReminderService.notificationIdFor(date, 0)), isFalse); // night-before passed
      expect(restored.any((s) => s.id == ReminderService.notificationIdFor(date, 1)), isFalse); // 06:00 passed
      expect(restored.any((s) => s.id == ReminderService.notificationIdFor(date, 2)), isTrue);  // 06:30 future
    });
  });

  group('resume/reboot reconciliation', () {
    test('reconcile cancels managed window and reschedules eligible future slots', () async {
      ReminderService.instance.configureForTesting(
        notificationService: fakeNotifications,
        prefsFactory: SharedPreferences.getInstance,
        now: () => DateTime(2026, 12, 7, 5, 0),
        itemsForWeekday: (_) async => [_item(1)],
        isCompleteForDate: (_) async => false,
      );
      await ReminderService.instance.saveSettings(
        const ReminderSettings(mode: ReminderMode.normal),
      );

      fakeNotifications.canceled.clear();
      fakeNotifications.scheduled.clear();
      await ReminderService.instance.reconcile();

      // Should have canceled managed IDs for window (-1..7 days).
      expect(fakeNotifications.canceled, isNotEmpty);
      expect(
        fakeNotifications.canceled,
        containsAll(ReminderService.notificationIdsForDate(DateTime(2026, 12, 7))),
      );

      // Should schedule future eligible slots.
      final todayMorning = ReminderService.notificationIdFor(DateTime(2026, 12, 7), 1);
      expect(fakeNotifications.scheduled.any((s) => s.id == todayMorning), isTrue);
      expect(fakeNotifications.scheduled.every((s) => s.scheduledLocal.isAfter(DateTime(2026, 12, 7, 5, 0))), isTrue);
    });
  });
}

