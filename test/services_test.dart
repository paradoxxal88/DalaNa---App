import 'package:dalana_app/models/app_categories.dart';
import 'package:dalana_app/services/checklist_service.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:dalana_app/services/demo_data_service.dart';
import 'package:dalana_app/services/statistics_service.dart';
import 'package:dalana_app/services/template_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

DateTime nextWeekday(DateTime from, int weekday) {
  var date = DateTime(from.year, from.month, from.day);
  while (date.weekday != weekday) {
    date = date.add(const Duration(days: 1));
  }
  return date;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(initTestDatabase);

  tearDown(() async {
    await DatabaseService.instance.resetForTesting();
  });

  test('creates the schema and seeds templates and weekdays only', () async {
    final db = await DatabaseService.instance.database;
    final versionRows = await db.rawQuery('PRAGMA user_version');

    expect(
      (versionRows.first.values.first as num).toInt(),
      DatabaseService.databaseVersion,
    );

    final templates = await TemplateService.instance.getTemplates();
    expect(templates.map((template) => template.name).toSet(), {
      'Class Day Essentials',
      'Laboratory Day',
      'Duty Day Essentials',
    });

    final monday = await ChecklistService.instance.getChecklistForWeekday(1);
    final tuesday = await ChecklistService.instance.getChecklistForWeekday(2);
    final wednesday = await ChecklistService.instance.getChecklistForWeekday(3);

    expect(monday, isNotNull);
    expect(tuesday, isNotNull);
    expect(wednesday, isNotNull);

    final mondayItems = await ChecklistService.instance.getChecklistItems(
      monday!.id,
    );
    final tuesdayItems = await ChecklistService.instance.getChecklistItems(
      tuesday!.id,
    );
    final wednesdayItems = await ChecklistService.instance.getChecklistItems(
      wednesday!.id,
    );

    expect(mondayItems, hasLength(7));
    expect(tuesdayItems, hasLength(5));
    expect(wednesdayItems, isEmpty);

    final sunday = await ChecklistService.instance.getChecklistForWeekday(7);
    expect(sunday, isNull);
  });

  test('adds, edits, deletes, and reorders checklist items', () async {
    final wednesday = await ChecklistService.instance.getChecklistForWeekday(3);
    expect(wednesday, isNotNull);

    final first = await ChecklistService.instance.addItem(
      checklistId: wednesday!.id,
      category: 'Books',
      name: 'First book',
    );
    final second = await ChecklistService.instance.addItem(
      checklistId: wednesday.id,
      category: 'Books',
      name: 'Second book',
    );
    final third = await ChecklistService.instance.addItem(
      checklistId: wednesday.id,
      category: 'Books',
      name: 'Third book',
    );

    await ChecklistService.instance.reorderItems(
      checklistId: wednesday.id,
      category: 'Books',
      orderedItemIds: [third.id, first.id, second.id],
    );

    var items = await ChecklistService.instance.getChecklistItems(wednesday.id);
    expect(items.map((item) => item.name), [
      'Third book',
      'First book',
      'Second book',
    ]);

    await ChecklistService.instance.updateItem(
      first.id,
      name: 'First book updated',
      category: 'Papers',
    );

    items = await ChecklistService.instance.getChecklistItems(wednesday.id);
    expect(
      items.where((item) => item.category == 'Books').map((item) => item.name),
      ['Third book', 'Second book'],
    );
    expect(
      items.where((item) => item.category == 'Papers').map((item) => item.name),
      ['First book updated'],
    );

    await ChecklistService.instance.deleteItem(second.id);

    items = await ChecklistService.instance.getChecklistItems(wednesday.id);
    expect(items.map((item) => item.name), [
      'Third book',
      'First book updated',
    ]);
    expect(AppCategories.values, containsAll(['Books', 'Papers', 'Equipment']));
  });

  test('keeps completion isolated by date and Sunday empty', () async {
    final monday = await ChecklistService.instance.getChecklistForWeekday(1);
    final items = await ChecklistService.instance.getChecklistItems(monday!.id);
    final item = items.first;

    final firstDate = DateTime(2026, 11, 9);
    final secondDate = DateTime(2026, 11, 16);

    await ChecklistService.instance.setItemCompleted(
      date: firstDate,
      item: item,
      isCompleted: true,
    );
    await ChecklistService.instance.setItemCompleted(
      date: secondDate,
      item: item,
      isCompleted: false,
    );

    final firstEntry = await ChecklistService.instance.getEntryForItem(
      date: firstDate,
      sourceItemId: item.id,
    );
    final secondEntry = await ChecklistService.instance.getEntryForItem(
      date: secondDate,
      sourceItemId: item.id,
    );

    expect(firstEntry?.isCompleted, isTrue);
    expect(secondEntry?.isCompleted, isFalse);
    expect(firstEntry?.name, item.name);
    expect(firstEntry?.category, item.category);

    final sunday = await ChecklistService.instance.getDayChecklist(
      DateTime(2026, 11, 29),
    );
    expect(sunday.checklist, isNull);
    expect(sunday.items, isEmpty);
  });

  test('preserves snapshot history when a checklist item is deleted', () async {
    final monday = await ChecklistService.instance.getChecklistForWeekday(1);
    final items = await ChecklistService.instance.getChecklistItems(monday!.id);
    final item = items.first;
    final date = DateTime(2026, 11, 9);

    await ChecklistService.instance.setItemCompleted(
      date: date,
      item: item,
      isCompleted: true,
    );

    await ChecklistService.instance.deleteItem(item.id);

    final entries = await ChecklistService.instance.getEntriesForDate(date);
    final historical = entries.firstWhere((entry) => entry.name == item.name);

    expect(historical.sourceItemId, isNull);
    expect(historical.category, item.category);
    expect(historical.isCompleted, isTrue);
    expect(
      await ChecklistService.instance.getEntryForItem(
        date: date,
        sourceItemId: item.id,
      ),
      isNull,
    );
  });

  test('creates and updates daily snapshots for today or tomorrow', () async {
    final nextMonday = nextWeekday(DateTime.now(), DateTime.monday);
    final day = await ChecklistService.instance.getDayChecklist(nextMonday);

    expect(day.checklist?.weekday, DateTime.monday);
    expect(day.items, hasLength(7));
    expect(day.items.every((item) => !item.isCompleted), isTrue);

    var entries = await ChecklistService.instance.getEntriesForDate(nextMonday);
    expect(entries, hasLength(7));

    final firstItem = day.items.first.item;
    await ChecklistService.instance.setItemCompleted(
      date: nextMonday,
      item: firstItem,
      isCompleted: true,
    );

    final reloaded = await ChecklistService.instance.getDayChecklist(
      nextMonday,
    );
    expect(reloaded.completedCount, 1);

    entries = await ChecklistService.instance.getEntriesForDate(nextMonday);
    expect(entries.where((entry) => entry.isCompleted), hasLength(1));
  });

  test(
    'supports template create, update, merge, replace, and delete',
    () async {
      expect(
        await TemplateService.instance.addTemplate('Exam Day', {
          'Books': ['Reviewer'],
          'Papers': ['Notes'],
          'Equipment': ['Calculator'],
        }),
        isTrue,
      );

      expect(
        await TemplateService.instance.addTemplate('Exam Day', {
          'Books': ['Another reviewer'],
        }),
        isFalse,
      );

      var exam = await TemplateService.instance.getTemplateByName('Exam Day');
      expect(exam, isNotNull);
      expect(exam!.itemCount, 3);

      expect(
        await TemplateService.instance.updateTemplate(
          exam.id,
          'Exam Day Updated',
          {
            'Books': ['Reviewer 2'],
            'Papers': ['Notes 2'],
          },
        ),
        isTrue,
      );

      exam = await TemplateService.instance.getTemplate(exam.id);
      expect(exam?.name, 'Exam Day Updated');
      expect(exam?.itemCount, 2);

      final wednesday = await ChecklistService.instance.getChecklistForWeekday(
        3,
      );
      await ChecklistService.instance.addItem(
        checklistId: wednesday!.id,
        category: 'Books',
        name: 'Existing book',
      );

      expect(
        await TemplateService.instance.applyTemplate(
          checklistId: wednesday.id,
          templateId: exam!.id,
          replace: false,
        ),
        isTrue,
      );

      var items = await ChecklistService.instance.getChecklistItems(
        wednesday.id,
      );
      expect(items.map((item) => item.name), contains('Existing book'));
      expect(items.map((item) => item.name), contains('Reviewer 2'));
      expect(items.map((item) => item.name), contains('Notes 2'));

      expect(
        await TemplateService.instance.applyTemplate(
          checklistId: wednesday.id,
          templateId: exam.id,
          replace: true,
        ),
        isTrue,
      );

      items = await ChecklistService.instance.getChecklistItems(wednesday.id);
      expect(
        items.map((item) => item.name),
        unorderedEquals(['Reviewer 2', 'Notes 2']),
      );

      final laboratory = await TemplateService.instance.getTemplateByName(
        'Laboratory Day',
      );
      expect(
        await TemplateService.instance.updateTemplate(
          exam.id,
          laboratory!.name,
          {
            'Books': ['Reviewer 3'],
          },
        ),
        isFalse,
      );

      await TemplateService.instance.deleteTemplate(exam.id);
      expect(await TemplateService.instance.getTemplate(exam.id), isNull);
    },
  );

  test('calculates 30-day packing rate and most forgotten items', () async {
    final monday = await ChecklistService.instance.getChecklistForWeekday(1);
    final items = await ChecklistService.instance.getChecklistItems(monday!.id);
    final dates = [
      DateTime(2026, 11, 9),
      DateTime(2026, 11, 16),
      DateTime(2026, 11, 23),
    ];

    for (final date in dates) {
      for (final item in items) {
        await ChecklistService.instance.setItemCompleted(
          date: date,
          item: item,
          isCompleted: false,
        );
      }
    }

    await ChecklistService.instance.setItemCompleted(
      date: dates[0],
      item: items[0],
      isCompleted: true,
    );
    await ChecklistService.instance.setItemCompleted(
      date: dates[1],
      item: items[0],
      isCompleted: true,
    );

    final summary = await StatisticsService.instance.getSummary(
      now: DateTime(2026, 12, 4),
    );

    expect(summary.last30Scheduled, 21);
    expect(summary.last30Completed, 2);
    expect(summary.last30Missed, 19);
    expect(summary.last30Days, hasLength(3));
    expect(summary.last30PackingRate, closeTo(2 / 21, 0.0001));
    expect(summary.mostForgotten, isNotEmpty);
    expect(summary.mostForgotten.length, lessThanOrEqualTo(5));
    expect(
      summary.mostForgotten.any(
        (item) => item.name == items[1].name && item.missed == 3,
      ),
      isTrue,
    );
  });

  test('seeds and clears demo data without touching real records', () async {
    final now = DateTime(2026, 12, 4);
    final monday = await ChecklistService.instance.getChecklistForWeekday(1);
    final items = await ChecklistService.instance.getChecklistItems(monday!.id);
    final realDate = DateTime(2026, 11, 23); // Monday, inside 30-day window

    await ChecklistService.instance.setItemCompleted(
      date: realDate,
      item: items.first,
      isCompleted: true,
    );

    final firstInsert = await DemoDataService.instance.seedDemoData(now: now);
    final secondInsert = await DemoDataService.instance.seedDemoData(now: now);

    expect(firstInsert, greaterThan(0));
    expect(secondInsert, greaterThan(0));

    final db = await DatabaseService.instance.database;
    final demoRows = await db.query(
      'daily_checklist_entries',
      where: 'user_id = ? AND is_demo = 1',
      whereArgs: [DatabaseService.localUserId],
    );
    final realRows = await db.query(
      'daily_checklist_entries',
      where: 'user_id = ? AND is_demo = 0',
      whereArgs: [DatabaseService.localUserId],
    );

    expect(demoRows, isNotEmpty);
    expect(
      demoRows.any((row) => row['checklist_date'] == '2026-12-04'),
      isFalse,
    );
    expect(
      demoRows.any(
        (row) => DateTime.parse(row['checklist_date'] as String).weekday ==
            DateTime.sunday,
      ),
      isFalse,
    );

    // Real record is preserved and not duplicated as demo.
    final realForDate = realRows.where(
      (row) =>
          row['checklist_date'] == '2026-11-23' &&
          row['source_item_id'] == items.first.id,
    );
    expect(realForDate, hasLength(1));
    expect(realForDate.single['is_completed'], 1);

    final summary = await StatisticsService.instance.getSummary(now: now);
    expect(summary.last30Scheduled, greaterThan(0));
    expect(summary.last30Days, isNotEmpty);
    expect(summary.mostForgotten, isNotEmpty);

    final cleared = await DemoDataService.instance.clearDemoData();
    expect(cleared, greaterThan(0));

    final remainingDemo = await db.query(
      'daily_checklist_entries',
      where: 'user_id = ? AND is_demo = 1',
      whereArgs: [DatabaseService.localUserId],
    );
    final remainingReal = await db.query(
      'daily_checklist_entries',
      where: 'user_id = ? AND is_demo = 0',
      whereArgs: [DatabaseService.localUserId],
    );

    expect(remainingDemo, isEmpty);
    expect(
      remainingReal.any(
        (row) =>
            row['checklist_date'] == '2026-11-23' &&
            row['source_item_id'] == items.first.id &&
            row['is_completed'] == 1,
      ),
      isTrue,
    );
  });
}
