import 'package:dalana_app/models/model_utils.dart';
import 'package:dalana_app/services/checklist_service.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

DateTime futureWeekday(int weekday) {
  var date = dateOnly(DateTime.now()).add(const Duration(days: 1));
  while (date.weekday != weekday) {
    date = date.add(const Duration(days: 1));
  }
  return date;
}

Future<List<Map<String, Object?>>> entriesForDate(DateTime date) async {
  final db = await DatabaseService.instance.database;
  return db.query(
    'daily_checklist_entries',
    where: 'user_id = ? AND checklist_date = ?',
    whereArgs: [DatabaseService.localUserId, dateOnlyString(date)],
    orderBy: 'id ASC',
  );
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

  setUp(initTestDatabase);

  tearDown(() async {
    await DatabaseService.instance.resetForTesting();
  });

  test('returns existing checklist items and normalizes the date', () async {
    final monday = await ChecklistService.instance.getChecklistForWeekday(1);
    expect(monday, isNotNull);
    final liveItems = await ChecklistService.instance.getChecklistItems(
      monday!.id,
    );

    final date = futureWeekday(DateTime.monday);
    final before = await databaseSnapshot();

    final projection = await ChecklistService.instance
        .getDayChecklistForDisplay(
          DateTime(date.year, date.month, date.day, 23, 59),
        );

    expect(projection.date, date);
    expect(projection.checklist?.id, monday.id);
    expect(
      projection.items.map((item) => item.item.id).toList(),
      liveItems.map((item) => item.id).toList(),
    );
    expect(
      projection.items.map((item) => item.item.name).toList(),
      liveItems.map((item) => item.name).toList(),
    );
    expect(projection.items.every((item) => !item.isCompleted), isTrue);
    expect(projection.completedCount, 0);
    expect(projection.remainingCount, liveItems.length);
    expect(await entriesForDate(date), isEmpty);
    expect(await databaseSnapshot(), before);
  });

  test(
    'reflects completion status and counts without changing records',
    () async {
      final monday = await ChecklistService.instance.getChecklistForWeekday(1);
      expect(monday, isNotNull);
      final items = await ChecklistService.instance.getChecklistItems(
        monday!.id,
      );
      expect(items.length, greaterThanOrEqualTo(3));

      final date = futureWeekday(DateTime.monday);

      await ChecklistService.instance.setItemCompleted(
        date: date,
        item: items[0],
        isCompleted: true,
      );
      await ChecklistService.instance.setItemCompleted(
        date: date,
        item: items[1],
        isCompleted: true,
      );

      final before = await databaseSnapshot();

      final projection = await ChecklistService.instance
          .getDayChecklistForDisplay(date);

      final projectionById = {
        for (final item in projection.items) item.item.id: item,
      };
      expect(projectionById[items[0].id]?.isCompleted, isTrue);
      expect(projectionById[items[1].id]?.isCompleted, isTrue);
      expect(projectionById[items[2].id]?.isCompleted, isFalse);
      expect(projection.completedCount, 2);
      expect(projection.remainingCount, items.length - 2);
      expect(projection.items, hasLength(items.length));
      expect(await entriesForDate(date), hasLength(2));
      expect(await databaseSnapshot(), before);
    },
  );

  test(
    'returns an empty projection for Sunday without writing records',
    () async {
      final sunday = futureWeekday(DateTime.sunday);
      final before = await databaseSnapshot();

      final projection = await ChecklistService.instance
          .getDayChecklistForDisplay(
            DateTime(sunday.year, sunday.month, sunday.day, 12),
          );

      expect(projection.date, sunday);
      expect(projection.checklist, isNull);
      expect(projection.items, isEmpty);
      expect(projection.completedCount, 0);
      expect(projection.remainingCount, 0);
      expect(await entriesForDate(sunday), isEmpty);
      expect(await databaseSnapshot(), before);
    },
  );

  test(
    'returns an empty projection when the weekday checklist is missing',
    () async {
      final wednesday = await ChecklistService.instance.getChecklistForWeekday(
        3,
      );
      expect(wednesday, isNotNull);
      await ChecklistService.instance.deleteChecklist(wednesday!.id);

      final date = futureWeekday(DateTime.wednesday);
      final before = await databaseSnapshot();

      final projection = await ChecklistService.instance
          .getDayChecklistForDisplay(date);

      expect(projection.date, date);
      expect(projection.checklist, isNull);
      expect(projection.items, isEmpty);
      expect(projection.completedCount, 0);
      expect(projection.remainingCount, 0);
      expect(await ChecklistService.instance.getChecklistForWeekday(3), isNull);
      expect(await entriesForDate(date), isEmpty);
      expect(await databaseSnapshot(), before);
    },
  );

  test(
    'keeps getDayChecklist behavior and shares the completion overlay',
    () async {
      final date = futureWeekday(DateTime.monday);

      final displayBeforeSnapshot = await ChecklistService.instance
          .getDayChecklistForDisplay(date);
      expect(await entriesForDate(date), isEmpty);

      final existing = await ChecklistService.instance.getDayChecklist(date);
      final snapshotEntries = await entriesForDate(date);

      expect(snapshotEntries, hasLength(existing.items.length));
      expect(existing.checklist?.id, displayBeforeSnapshot.checklist?.id);
      expect(
        existing.items.map((item) => item.item.id).toList(),
        displayBeforeSnapshot.items.map((item) => item.item.id).toList(),
      );
      expect(existing.completedCount, 0);
      expect(existing.remainingCount, existing.items.length);

      final firstItem = existing.items.first.item;
      await ChecklistService.instance.setItemCompleted(
        date: date,
        item: firstItem,
        isCompleted: true,
      );

      final existingAfterCompletion = await ChecklistService.instance
          .getDayChecklist(date);
      final displayAfterCompletion = await ChecklistService.instance
          .getDayChecklistForDisplay(date);

      expect(existingAfterCompletion.completedCount, 1);
      expect(displayAfterCompletion.completedCount, 1);
      expect(
        displayAfterCompletion.items
            .firstWhere((item) => item.item.id == firstItem.id)
            .isCompleted,
        isTrue,
      );
      expect(
        displayAfterCompletion.remainingCount,
        displayAfterCompletion.items.length - 1,
      );
    },
  );
}
