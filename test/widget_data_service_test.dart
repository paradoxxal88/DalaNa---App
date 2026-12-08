import 'dart:async';
import 'dart:convert';

import 'package:dalana_app/models/checklist.dart';
import 'package:dalana_app/models/model_utils.dart';
import 'package:dalana_app/models/reminder_settings.dart';
import 'package:dalana_app/services/checklist_service.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:dalana_app/services/widget_data_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

final DateTime _fridayMorning = DateTime(2026, 12, 4, 9, 0);
final DateTime _fridayAfterNightBefore = DateTime(2026, 12, 4, 20, 30);
final DateTime _sunday = DateTime(2026, 12, 6, 9);
final DateTime _monday = DateTime(2026, 12, 7, 9);

class SavedWidgetData {
  SavedWidgetData(this.key, this.json);

  final String key;
  final String json;
}

List<Map<String, Object?>> datesForPayload(Map<String, Object?> payload) {
  return (payload['dates'] as List).cast<Map<String, Object?>>();
}

Map<String, Object?> dateEntry(Map<String, Object?> payload, String date) {
  return datesForPayload(payload).firstWhere((e) => e['date'] == date);
}

Future<Map<String, List<Map<String, Object?>>>> databaseSnapshot() async {
  final db = await DatabaseService.instance.database;
  return {
    'checklists': await db.query('checklists', orderBy: 'id ASC'),
    'checklist_items': await db.query('checklist_items', orderBy: 'id ASC'),
    'daily_checklist_entries': await db.query(
      'daily_checklist_entries',
      orderBy: 'id ASC',
    ),
    'templates': await db.query('templates', orderBy: 'id ASC'),
    'template_items': await db.query('template_items', orderBy: 'id ASC'),
    'categories': await db.query('categories', orderBy: 'id ASC'),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<SavedWidgetData> saved;
  late int refreshCount;
  late List<List<DateTime>> scheduled;

  setUp(() async {
    await initTestDatabase();
    WidgetDataService.instance.resetForTesting();
    saved = [];
    refreshCount = 0;
    scheduled = [];
    final store = <String, String>{};
    WidgetDataService.instance.configureForTesting(
      now: () => _fridayMorning,
      reminderSettingsLoader: () async => const ReminderSettings(),
      readWidgetData: (key) async => store[key],
      saveWidgetData: (key, json) async {
        store[key] = json;
        saved.add(SavedWidgetData(key, json));
        return true;
      },
      updateWidget: () async {
        refreshCount++;
        return true;
      },
      scheduleUpdates: (times) async {
        scheduled.add(times);
        return true;
      },
    );
  });

  tearDown(() async {
    WidgetDataService.instance.resetForTesting();
    await DatabaseService.instance.resetForTesting();
  });

  test('builds payload starting today and includes selection metadata', () async {
    final payload = await WidgetDataService.instance.buildPayload();
    final dates = datesForPayload(payload);

    expect(payload['schemaVersion'], WidgetDataService.schemaVersion);
    expect(payload['generatedAt'], _fridayMorning.toUtc().toIso8601String());
    expect(payload['nightBeforeTime'], {'hour': 20, 'minute': 0});
    expect(payload['selectedDate'], isA<String>());
    expect(dates, hasLength(WidgetDataService.forecastDays));
    expect(dates.first['date'], '2026-12-04'); // today (Friday)
    expect(dates.first['weekday'], DateTime.friday);
    expect(dates.first['weekdayLabel'], 'Friday');
    expect(dates.first['isSunday'], false);
  });

  test('serializes readable weekday labels and weekday numbers', () async {
    final dates = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    );

    expect(dates.map((date) => date['weekdayLabel']).toList(), [
      'Friday',
      'Saturday',
      'Sunday',
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
    ]);
    expect(dates.map((date) => date['weekday']).toList(), [
      DateTime.friday,
      DateTime.saturday,
      DateTime.sunday,
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
    ]);
  });

  test('today incomplete during daytime selects today', () async {
    // Monday has a seeded checklist with unchecked items by default.
    WidgetDataService.instance.configureForTesting(now: () => _monday);
    final payload = await WidgetDataService.instance.buildPayload();
    final today = dateEntry(payload, '2026-12-07');

    expect(today['hasChecklist'], true);
    expect(today['remainingCount'], greaterThan(0));
    expect(payload['selectedDate'], '2026-12-07');
  });

  test('today completed during daytime selects tomorrow', () async {
    WidgetDataService.instance.configureForTesting(now: () => _monday);
    final checklist = await ChecklistService.instance.getChecklistForWeekday(DateTime.monday);
    expect(checklist, isNotNull);
    final items = await ChecklistService.instance.getChecklistItems(checklist!.id);
    for (final item in items) {
      await ChecklistService.instance.setItemCompleted(
        date: DateTime(2026, 12, 7),
        item: item,
        isCompleted: true,
      );
    }

    final payload = await WidgetDataService.instance.buildPayload();
    final today = dateEntry(payload, '2026-12-07');

    expect(today['remainingCount'], 0);
    expect(payload['selectedDate'], '2026-12-08');
  });

  test('night-before transition reached while today incomplete selects tomorrow', () async {
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 7, 20, 30), // Monday 20:30, default night-before is 20:00
    );

    final payload = await WidgetDataService.instance.buildPayload();
    final today = dateEntry(payload, '2026-12-07');

    expect(today['hasChecklist'], true);
    expect(today['remainingCount'], greaterThan(0));
    expect(payload['selectedDate'], '2026-12-08');
  });

  test('exact night-before time selects tomorrow', () async {
    WidgetDataService.instance.configureForTesting(now: () => DateTime(2026, 12, 7, 20, 0));

    final payload = await WidgetDataService.instance.buildPayload();
    expect(payload['selectedDate'], '2026-12-08');
  });

  test('custom night-before reminder time is respected', () async {
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 7, 20, 30), // after default 20:00
      reminderSettingsLoader: () async => const ReminderSettings(
        nightBeforeTime: ReminderTime(hour: 21, minute: 30),
      ),
    );

    final payload = await WidgetDataService.instance.buildPayload();

    expect(payload['nightBeforeTime'], {'hour': 21, 'minute': 30});
    // 20:30 is before custom 21:30, and today has unchecked items -> show today.
    expect(payload['selectedDate'], '2026-12-07');
  });

  test('custom night-before transition selects tomorrow after custom time', () async {
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 7, 21, 30),
      reminderSettingsLoader: () async => const ReminderSettings(
        nightBeforeTime: ReminderTime(hour: 21, minute: 30),
      ),
    );

    final payload = await WidgetDataService.instance.buildPayload();
    expect(payload['selectedDate'], '2026-12-08');
  });

  test(
    'Sunday displays Monday checklist (selectedDate is Monday)',
    () async {
      WidgetDataService.instance.configureForTesting(now: () => _sunday);

      final payload = await WidgetDataService.instance.buildPayload();
      final dates = datesForPayload(payload);
      final sunday = dateEntry(payload, '2026-12-06');
      final monday = dateEntry(payload, '2026-12-07');

      expect(dates.first['date'], '2026-12-06'); // today is Sunday
      expect(sunday['isSunday'], true);
      expect(sunday['hasChecklist'], false);
      expect(sunday['items'], isEmpty);
      expect(monday['hasChecklist'], true);
      expect(monday['items'], isNotEmpty);
      expect(payload['selectedDate'], '2026-12-07');
    },
  );

  test('before night-before with incomplete checklist shows today; next day empty state is preserved', () async {
    // Tuesday has seeded items by default; use Tuesday as "today".
    WidgetDataService.instance.configureForTesting(now: () => DateTime(2026, 12, 8, 9, 0));

    final payload = await WidgetDataService.instance.buildPayload();
    final tuesday = dateEntry(payload, '2026-12-08');
    final wednesday = dateEntry(payload, '2026-12-09');

    expect(tuesday['hasChecklist'], true);
    expect(tuesday['remainingCount'], greaterThan(0));
    expect(payload['selectedDate'], '2026-12-08');

    // Wednesday exists in seed but has no seeded items (empty checklist).
    expect(wednesday['date'], '2026-12-09');
    expect(wednesday['hasChecklist'], true);
    expect(wednesday['totalCount'], 0);
    expect(wednesday['items'], isEmpty);
  });

  test('calculates completed and remaining item counts', () async {
    WidgetDataService.instance.configureForTesting(now: () => _sunday);
    final mondayChecklist = await ChecklistService.instance.getChecklistForWeekday(1);
    expect(mondayChecklist, isNotNull);
    final items = await ChecklistService.instance.getChecklistItems(mondayChecklist!.id);
    expect(items.length, greaterThanOrEqualTo(2));

    final monday = DateTime(2026, 12, 7);
    await ChecklistService.instance.setItemCompleted(
      date: monday,
      item: items[0],
      isCompleted: true,
    );
    await ChecklistService.instance.setItemCompleted(
      date: monday,
      item: items[1],
      isCompleted: true,
    );

    final payload = await WidgetDataService.instance.buildPayload();
    final entry = dateEntry(payload, '2026-12-07');

    expect(entry['totalCount'], items.length);
    expect(entry['completedCount'], 2);
    expect(entry['remainingCount'], items.length - 2);
    expect(
      (entry['items'] as List).cast<Map<String, Object?>>().where(
        (item) => item['isCompleted'] == true,
      ),
      hasLength(2),
    );
  });

  test('serializes item name, category, completion, and position', () async {
    WidgetDataService.instance.configureForTesting(now: () => _sunday);
    final mondayChecklist = await ChecklistService.instance.getChecklistForWeekday(1);
    expect(mondayChecklist, isNotNull);
    final items = await ChecklistService.instance.getChecklistItems(mondayChecklist!.id);
    expect(items, isNotEmpty);

    await ChecklistService.instance.setItemCompleted(
      date: DateTime(2026, 12, 7),
      item: items.first,
      isCompleted: true,
    );

    final payload = await WidgetDataService.instance.buildPayload();
    final entry = dateEntry(payload, '2026-12-07');
    final serializedItems = (entry['items'] as List).cast<Map<String, Object?>>();

    final expectedItems = [
      for (var index = 0; index < items.length; index++)
        {
          'name': items[index].name,
          'category': items[index].category,
          'isCompleted': index == 0,
          'position': items[index].position,
        },
    ];

    expect(serializedItems, expectedItems);
  });

  test('includes multiple consecutive local dates starting today', () async {
    final dates = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    );

    expect(dates, hasLength(WidgetDataService.forecastDays));
    expect(dates.map((date) => date['date']).toSet(), hasLength(dates.length));

    final firstDate = DateTime.parse(dates.first['date'] as String);
    expect(firstDate, DateTime(2026, 12, 4));
    for (var index = 0; index < dates.length; index++) {
      final expected = DateTime(
        firstDate.year,
        firstDate.month,
        firstDate.day + index,
      );
      expect(dates[index]['date'], dateOnlyString(expected));
      expect(dates[index]['weekday'], expected.weekday);
      expect(dates[index].containsKey('hasChecklist'), isTrue);
      expect(dates[index].containsKey('items'), isTrue);
    }
  });

  test('represents a missing checklist without fabricating items', () async {
    final tuesday = await ChecklistService.instance.getChecklistForWeekday(2);
    expect(tuesday, isNotNull);
    await ChecklistService.instance.deleteChecklist(tuesday!.id);
    WidgetDataService.instance.configureForTesting(now: () => _monday);

    final entry = dateEntry(
      await WidgetDataService.instance.buildPayload(),
      '2026-12-08',
    );

    expect(entry['hasChecklist'], false);
    expect(entry['totalCount'], 0);
    expect(entry['completedCount'], 0);
    expect(entry['remainingCount'], 0);
    expect(entry['items'], isEmpty);
    expect(await ChecklistService.instance.getChecklistForWeekday(2), isNull);
  });

  test('distinguishes an empty checklist from a missing checklist', () async {
    final tuesday = await ChecklistService.instance.getChecklistForWeekday(2);
    expect(tuesday, isNotNull);
    final items = await ChecklistService.instance.getChecklistItems(tuesday!.id);
    expect(items, isNotEmpty);
    for (final item in items) {
      await ChecklistService.instance.deleteItem(item.id);
    }
    WidgetDataService.instance.configureForTesting(now: () => _monday);

    final entry = dateEntry(
      await WidgetDataService.instance.buildPayload(),
      '2026-12-08',
    );

    expect(entry['hasChecklist'], true);
    expect(entry['totalCount'], 0);
    expect(entry['completedCount'], 0);
    expect(entry['remainingCount'], 0);
    expect(entry['items'], isEmpty);
  });

  test('round-trips the payload through JSON encoding and decoding', () async {
    final payload = await WidgetDataService.instance.buildPayload();
    final encoded = jsonEncode(payload);
    final decoded = jsonDecode(encoded) as Map<String, Object?>;

    expect(decoded, payload);
    expect(decoded['schemaVersion'], WidgetDataService.schemaVersion);
    expect(decoded['nightBeforeTime'], payload['nightBeforeTime']);
    expect(decoded['selectedDate'], payload['selectedDate']);
    expect(datesForPayload(decoded), hasLength(WidgetDataService.forecastDays));
  });

  test('does not mutate SQLite while building and caching widget data', () async {
    final before = await databaseSnapshot();

    final result = await WidgetDataService.instance.cacheWidgetData();

    expect(result, true);
    expect(saved, hasLength(1));
    expect(saved.single.key, WidgetDataService.widgetDataKey);
    expect(await databaseSnapshot(), before);
  });

  test('uses mocked plugin channel calls without an Android device', () async {
    WidgetDataService.instance.resetForTesting();
    WidgetDataService.instance.configureForTesting(
      now: () => _fridayMorning,
      reminderSettingsLoader: () async => const ReminderSettings(),
      readWidgetData: (_) async => null,
    );

    final calls = <MethodCall>[];
    const channel = MethodChannel('home_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    final result = await WidgetDataService.instance.cacheWidgetData();

    expect(result, true);
    expect(
      calls.map((call) => call.method).toList(),
      containsAllInOrder(['saveWidgetData', 'updateWidget']),
    );

    final saveCall = calls.firstWhere((call) => call.method == 'saveWidgetData');
    final saveArguments = saveCall.arguments as Map<Object?, Object?>;
    expect(saveArguments['id'], WidgetDataService.widgetDataKey);
    final decoded =
        jsonDecode(saveArguments['data'] as String) as Map<String, Object?>;
    expect(decoded['schemaVersion'], WidgetDataService.schemaVersion);
    expect(decoded['nightBeforeTime'], {'hour': 20, 'minute': 0});
    expect(datesForPayload(decoded), hasLength(WidgetDataService.forecastDays));

    final updateCall = calls.firstWhere((call) => call.method == 'updateWidget');
    final updateArguments = updateCall.arguments as Map<Object?, Object?>;
    expect(
      updateArguments['android'],
      WidgetDataService.androidWidgetProviderName,
    );
  });

  test('returns false without throwing when caching fails', () async {
    WidgetDataService.instance.configureForTesting(
      saveWidgetData: (_, _) async => throw StateError('cache unavailable'),
    );

    final result = await WidgetDataService.instance.cacheWidgetData();

    expect(result, false);
    expect(refreshCount, 0);
  });

  test('keeps cached data when the widget refresh fails', () async {
    WidgetDataService.instance.configureForTesting(
      updateWidget: () async => throw StateError('no widget provider'),
    );

    final result = await WidgetDataService.instance.cacheWidgetData();

    expect(result, true);
    expect(saved, hasLength(1));
  });

  test('schedules midnight and night-before widget refresh after caching', () async {
    // now is 09:00, night-before default is 20:00 same day => next is today 20:00
    final result = await WidgetDataService.instance.cacheWidgetData();

    expect(result, true);
    expect(scheduled, hasLength(1));
    expect(
      scheduled.single,
      containsAll([DateTime(2026, 12, 5), DateTime(2026, 12, 4, 20, 0)]),
    );
  });

  test('schedules next-day night-before when today transition already passed', () async {
    WidgetDataService.instance.configureForTesting(now: () => _fridayAfterNightBefore);

    final result = await WidgetDataService.instance.cacheWidgetData();

    expect(result, true);
    expect(scheduled, hasLength(1));
    expect(
      scheduled.single,
      containsAll([DateTime(2026, 12, 5), DateTime(2026, 12, 5, 20, 0)]),
    );
  });

  test('date rollover / resume rebuild selects new day and schedules new transitions', () async {
    // Day 1 (Monday) before night-before: shows today when incomplete.
    WidgetDataService.instance.configureForTesting(now: () => _monday);
    final day1 = await WidgetDataService.instance.buildPayload();
    expect(day1['selectedDate'], '2026-12-07');
    expect(datesForPayload(day1).first['date'], '2026-12-07');

    // Simulate app resume after midnight (Tuesday morning). Rebuild should roll over.
    WidgetDataService.instance.configureForTesting(now: () => DateTime(2026, 12, 8, 9, 0));
    final day2 = await WidgetDataService.instance.buildPayload();
    expect(day2['selectedDate'], '2026-12-08'); // Tuesday has unchecked items
    expect(datesForPayload(day2).first['date'], '2026-12-08');

    final result = await WidgetDataService.instance.cacheWidgetData();
    expect(result, true);
    // Last schedule call should be for Tuesday's midnight+night-before.
    expect(
      scheduled.last,
      containsAll([DateTime(2026, 12, 9), DateTime(2026, 12, 8, 20, 0)]),
    );
  });

  test('transition already occurred then night-before changed later stays on tomorrow', () async {
    final store = <String, String>{};
    // First build at 20:30 with default 20:00 night-before => transition reached.
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 7, 20, 30), // Monday
      reminderSettingsLoader: () async => const ReminderSettings(),
      readWidgetData: (key) async => store[key],
      saveWidgetData: (key, value) async {
        store[key] = value;
        saved.add(SavedWidgetData(key, value));
        return true;
      },
    );

    final first = await WidgetDataService.instance.buildPayload();
    expect(first['selectedDate'], '2026-12-08');
    expect(store[WidgetDataService.transitionDateKey], '2026-12-07');

    // User changes night-before to 21:30 later the same local date (now 20:45).
    // Transition already occurred for 2026-12-07, so it must NOT revert to today.
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 7, 20, 45),
      reminderSettingsLoader: () async => const ReminderSettings(
        nightBeforeTime: ReminderTime(hour: 21, minute: 30),
      ),
      readWidgetData: (key) async => store[key],
      saveWidgetData: (key, value) async {
        store[key] = value;
        saved.add(SavedWidgetData(key, value));
        return true;
      },
    );

    final afterChange = await WidgetDataService.instance.buildPayload();
    expect(afterChange['nightBeforeTime'], {'hour': 21, 'minute': 30});
    expect(afterChange['selectedDate'], '2026-12-08');
  });

  test('new local date uses newly configured transition time', () async {
    final store = <String, String>{
      // Marker from previous local date should not affect the new date.
      WidgetDataService.transitionDateKey: '2026-12-07',
    };
    // Tuesday morning, before new 21:30 night-before. Tuesday has unchecked items.
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 8, 20, 45),
      reminderSettingsLoader: () async => const ReminderSettings(
        nightBeforeTime: ReminderTime(hour: 21, minute: 30),
      ),
      readWidgetData: (key) async => store[key],
      saveWidgetData: (key, value) async {
        store[key] = value;
        return true;
      },
    );

    final beforeNewTransition = await WidgetDataService.instance.buildPayload();
    expect(beforeNewTransition['selectedDate'], '2026-12-08');

    // Same day after new 21:30 transition => tomorrow.
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 8, 21, 30),
      reminderSettingsLoader: () async => const ReminderSettings(
        nightBeforeTime: ReminderTime(hour: 21, minute: 30),
      ),
      readWidgetData: (key) async => store[key],
      saveWidgetData: (key, value) async {
        store[key] = value;
        return true;
      },
    );

    final afterNewTransition = await WidgetDataService.instance.buildPayload();
    expect(afterNewTransition['selectedDate'], '2026-12-09');
    expect(store[WidgetDataService.transitionDateKey], '2026-12-08');
  });

  test('payload window is anchored to current local date (no stale old window)', () async {
    WidgetDataService.instance.configureForTesting(now: () => DateTime(2026, 12, 10, 9, 0));
    final payload = await WidgetDataService.instance.buildPayload();
    final dates = datesForPayload(payload);

    expect(dates.first['date'], '2026-12-10');
    expect(dates.last['date'], '2026-12-17');
    expect(payload['selectedDate'], isIn(dates.map((d) => d['date']).toList()));
    // The payload never contains an old date outside the 8-day window.
    expect(dates.map((d) => d['date']), isNot(contains('2026-12-04')));
  });

  test('missing selected date entry falls back safely to tomorrow/today window only', () async {
    // Simulate a loader that returns no checklist for tomorrow (missing) while today exists.
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 7, 20, 30), // after transition => selects tomorrow
      checklistLoader: (date) async {
        if (dateOnlyString(date) == '2026-12-08') {
          return DayChecklist(date: date, checklist: null, items: const []);
        }
        return ChecklistService.instance.getDayChecklistForDisplay(date);
      },
    );

    final payload = await WidgetDataService.instance.buildPayload();
    final tomorrow = dateEntry(payload, '2026-12-08');
    expect(payload['selectedDate'], '2026-12-08');
    // Missing tomorrow is represented as missing checklist (safe state), not stale data.
    expect(tomorrow['hasChecklist'], false);
    expect(tomorrow['items'], isEmpty);
  });

  test('valid empty and missing checklist states remain correct with time-aware selection', () async {
    // Missing today before night-before with incomplete? no - missing means no checklist.
    // Use a day where today is missing and tomorrow is an empty checklist.
    final tuesday = await ChecklistService.instance.getChecklistForWeekday(2);
    expect(tuesday, isNotNull);
    await ChecklistService.instance.deleteChecklist(tuesday!.id); // missing Tuesday

    final wednesday = await ChecklistService.instance.getChecklistForWeekday(3);
    expect(wednesday, isNotNull);
    final wedItems = await ChecklistService.instance.getChecklistItems(wednesday!.id);
    for (final item in wedItems) {
      await ChecklistService.instance.deleteItem(item.id);
    }

    // Tuesday 09:00, before night-before: today missing => select tomorrow (Wed, empty checklist).
    WidgetDataService.instance.configureForTesting(now: () => DateTime(2026, 12, 8, 9, 0));
    final payload = await WidgetDataService.instance.buildPayload();
    final tue = dateEntry(payload, '2026-12-08');
    final wed = dateEntry(payload, '2026-12-09');

    expect(tue['hasChecklist'], false);
    expect(tue['totalCount'], 0);
    expect(tue['items'], isEmpty);
    expect(wed['hasChecklist'], true);
    expect(wed['totalCount'], 0);
    expect(wed['items'], isEmpty);
    expect(payload['selectedDate'], '2026-12-09');
  });

  test('clock/date refresh recomputes schedule from current local now', () async {
    // Simulates app-open/resume refresh after a timezone/clock change was observed by OS.
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 7, 19, 0), // Monday 19:00 local
      reminderSettingsLoader: () async => const ReminderSettings(
        nightBeforeTime: ReminderTime(hour: 20, minute: 0),
      ),
    );
    await WidgetDataService.instance.cacheWidgetData();
    expect(
      scheduled.last,
      containsAll([DateTime(2026, 12, 8), DateTime(2026, 12, 7, 20, 0)]),
    );

    // After clock/timezone adjustment and next refresh, schedule uses new local now.
    WidgetDataService.instance.configureForTesting(
      now: () => DateTime(2026, 12, 7, 21, 0),
      reminderSettingsLoader: () async => const ReminderSettings(
        nightBeforeTime: ReminderTime(hour: 20, minute: 0),
      ),
    );
    await WidgetDataService.instance.cacheWidgetData();
    expect(
      scheduled.last,
      containsAll([DateTime(2026, 12, 8), DateTime(2026, 12, 8, 20, 0)]),
    );
  });

  test('dedupes concurrent refreshes and reruns once for latest data', () async {
    var loadCount = 0;
    final firstLoadStarted = Completer<void>();
    final allowFirstLoad = Completer<void>();

    WidgetDataService.instance.configureForTesting(
      now: () => _fridayMorning,
      reminderSettingsLoader: () async => const ReminderSettings(),
      saveWidgetData: (key, json) async {
        saved.add(SavedWidgetData(key, json));
        return true;
      },
      updateWidget: () async {
        refreshCount++;
        return true;
      },
      scheduleUpdates: (times) async {
        scheduled.add(times);
        return true;
      },
      checklistLoader: (date) async {
        loadCount++;
        if (loadCount == 1) {
          firstLoadStarted.complete();
          await allowFirstLoad.future;
        }
        return DayChecklist(date: date, checklist: null, items: const []);
      },
    );

    final first = WidgetDataService.instance.cacheWidgetData();
    await firstLoadStarted.future;
    final second = WidgetDataService.instance.cacheWidgetData();

    // First pass is blocked on the first date load; second call is deduped.
    await Future<void>.delayed(Duration.zero);
    expect(loadCount, 1);

    allowFirstLoad.complete();
    expect(await first, true);
    expect(await second, true);

    // One rerun pass happened to include mutations during the in-flight build.
    expect(loadCount, 16);
    expect(saved, hasLength(2));
    expect(refreshCount, 2);
  });
}
