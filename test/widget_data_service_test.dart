import 'dart:async';
import 'dart:convert';

import 'package:dalana_app/models/checklist.dart';
import 'package:dalana_app/models/model_utils.dart';
import 'package:dalana_app/services/checklist_service.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:dalana_app/services/widget_data_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

final DateTime _friday = DateTime(2026, 12, 4, 15, 30);
final DateTime _saturday = DateTime(2026, 12, 5, 9);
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
    WidgetDataService.instance.configureForTesting(
      now: () => _friday,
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
    );
  });

  tearDown(() async {
    WidgetDataService.instance.resetForTesting();
    await DatabaseService.instance.resetForTesting();
  });

  test('selects tomorrow as the first payload date', () async {
    final payload = await WidgetDataService.instance.buildPayload();
    final dates = datesForPayload(payload);

    expect(payload['schemaVersion'], WidgetDataService.schemaVersion);
    expect(payload['generatedAt'], _friday.toUtc().toIso8601String());
    expect(dates, hasLength(WidgetDataService.forecastDays));
    expect(dates.first['date'], '2026-12-05');
    expect(dates.first['weekday'], DateTime.saturday);
    expect(dates.first['weekdayLabel'], 'Saturday');
    expect(dates.first['isSunday'], false);
  });

  test('serializes readable weekday labels and weekday numbers', () async {
    final dates = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    );

    expect(dates.map((date) => date['weekdayLabel']).toList(), [
      'Saturday',
      'Sunday',
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
    ]);
    expect(dates.map((date) => date['weekday']).toList(), [
      DateTime.saturday,
      DateTime.sunday,
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
      DateTime.saturday,
    ]);
  });

  test(
    'Saturday uses Sunday empty state instead of stale Saturday data',
    () async {
      WidgetDataService.instance.configureForTesting(now: () => _saturday);

      final dates = datesForPayload(
        await WidgetDataService.instance.buildPayload(),
      );
      final sunday = dates.first;

      expect(sunday['date'], '2026-12-06');
      expect(sunday['weekday'], DateTime.sunday);
      expect(sunday['weekdayLabel'], 'Sunday');
      expect(sunday['isSunday'], true);
      expect(sunday['hasChecklist'], false);
      expect(sunday['totalCount'], 0);
      expect(sunday['completedCount'], 0);
      expect(sunday['remainingCount'], 0);
      expect(sunday['items'], isEmpty);

      final monday = dates[1];
      expect(monday['date'], '2026-12-07');
      expect(monday['hasChecklist'], true);
      expect(monday['items'], isNotEmpty);
    },
  );

  test('Sunday uses Monday checklist for tomorrow', () async {
    WidgetDataService.instance.configureForTesting(now: () => _sunday);

    final tomorrow = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    ).first;

    expect(tomorrow['date'], '2026-12-07');
    expect(tomorrow['weekday'], DateTime.monday);
    expect(tomorrow['weekdayLabel'], 'Monday');
    expect(tomorrow['isSunday'], false);
    expect(tomorrow['hasChecklist'], true);
    expect(tomorrow['totalCount'], greaterThan(0));
    expect(tomorrow['items'], isNotEmpty);
  });

  test('calculates completed and remaining item counts', () async {
    WidgetDataService.instance.configureForTesting(now: () => _sunday);
    final monday = await ChecklistService.instance.getChecklistForWeekday(1);
    expect(monday, isNotNull);
    final items = await ChecklistService.instance.getChecklistItems(monday!.id);
    expect(items.length, greaterThanOrEqualTo(2));

    final tomorrow = DateTime(2026, 12, 7);
    await ChecklistService.instance.setItemCompleted(
      date: tomorrow,
      item: items[0],
      isCompleted: true,
    );
    await ChecklistService.instance.setItemCompleted(
      date: tomorrow,
      item: items[1],
      isCompleted: true,
    );

    final entry = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    ).first;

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
    final monday = await ChecklistService.instance.getChecklistForWeekday(1);
    expect(monday, isNotNull);
    final items = await ChecklistService.instance.getChecklistItems(monday!.id);
    expect(items, isNotEmpty);

    await ChecklistService.instance.setItemCompleted(
      date: DateTime(2026, 12, 7),
      item: items.first,
      isCompleted: true,
    );

    final entry = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    ).first;
    final serializedItems = (entry['items'] as List)
        .cast<Map<String, Object?>>();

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

  test('includes multiple consecutive future local dates', () async {
    final dates = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    );

    expect(dates, hasLength(WidgetDataService.forecastDays));
    expect(dates.map((date) => date['date']).toSet(), hasLength(dates.length));

    final firstDate = DateTime.parse(dates.first['date'] as String);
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

    final entry = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    ).first;

    expect(entry['date'], '2026-12-08');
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
    final items = await ChecklistService.instance.getChecklistItems(
      tuesday!.id,
    );
    expect(items, isNotEmpty);
    for (final item in items) {
      await ChecklistService.instance.deleteItem(item.id);
    }
    WidgetDataService.instance.configureForTesting(now: () => _monday);

    final entry = datesForPayload(
      await WidgetDataService.instance.buildPayload(),
    ).first;

    expect(entry['date'], '2026-12-08');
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
    expect(decoded['generatedAt'], payload['generatedAt']);
    expect(datesForPayload(decoded), hasLength(WidgetDataService.forecastDays));
  });

  test(
    'does not mutate SQLite while building and caching widget data',
    () async {
      final before = await databaseSnapshot();

      final result = await WidgetDataService.instance.cacheWidgetData();

      expect(result, true);
      expect(saved, hasLength(1));
      expect(saved.single.key, WidgetDataService.widgetDataKey);
      expect(await databaseSnapshot(), before);
    },
  );

  test('uses mocked plugin channel calls without an Android device', () async {
    WidgetDataService.instance.resetForTesting();
    WidgetDataService.instance.configureForTesting(now: () => _friday);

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

    final saveCall = calls.firstWhere(
      (call) => call.method == 'saveWidgetData',
    );
    final saveArguments = saveCall.arguments as Map<Object?, Object?>;
    expect(saveArguments['id'], WidgetDataService.widgetDataKey);
    final decoded =
        jsonDecode(saveArguments['data'] as String) as Map<String, Object?>;
    expect(decoded['schemaVersion'], WidgetDataService.schemaVersion);
    expect(datesForPayload(decoded), hasLength(WidgetDataService.forecastDays));

    final updateCall = calls.firstWhere(
      (call) => call.method == 'updateWidget',
    );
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

  test('schedules a local-midnight widget refresh after caching', () async {
    final result = await WidgetDataService.instance.cacheWidgetData();

    expect(result, true);
    expect(scheduled, hasLength(1));
    // _friday is 2026-12-04; next local midnight is 2026-12-05.
    expect(scheduled.single, [DateTime(2026, 12, 5)]);
  });

  test('dedupes concurrent refreshes and reruns once for latest data', () async {
    var loadCount = 0;
    final firstLoadStarted = Completer<void>();
    final allowFirstLoad = Completer<void>();

    WidgetDataService.instance.configureForTesting(
      now: () => _friday,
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
