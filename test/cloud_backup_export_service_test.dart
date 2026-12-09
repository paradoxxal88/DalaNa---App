import 'package:dalana_app/models/cloud_backup_snapshot.dart';
import 'package:dalana_app/services/cloud_backup_export_service.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await initTestDatabase();
    await _clearLocalData();
  });

  tearDown(() async {
    await DatabaseService.instance.resetForTesting();
  });

  group('CloudBackupExportService', () {
    test('maps categories with deterministic IDs and metadata', () async {
      await _insertCategory(
        id: 7,
        name: 'Books',
        nameNormalized: 'books',
        position: 2,
        createdAt: '2026-02-01T01:00:00.000Z',
        updatedAt: '2026-02-01T02:00:00.000Z',
      );

      final snapshot = await CloudBackupExportService.instance.buildSnapshot();

      expect(snapshot.backupId, 'guest_local_copy_v1');
      expect(snapshot.sourceProfile, 'local');
      expect(snapshot.schemaVersion, 3);
      expect(snapshot.mode, 'copy');
      expect(snapshot.categories, hasLength(1));
      final category = snapshot.categories.single;
      expect(category.firestoreDocId, 'cat_7');
      expect(category.sourceLocalId, 7);
      expect(category.name, 'Books');
      expect(category.nameNormalized, 'books');
      expect(category.position, 2);
      expect(category.createdAtLocal, '2026-02-01T01:00:00.000Z');
      expect(category.updatedAtLocal, '2026-02-01T02:00:00.000Z');
    });

    test('maps weekday checklists with deterministic weekday IDs', () async {
      await _insertChecklist(id: 10, weekday: 1, name: 'Monday');
      await _insertChecklist(id: 11, weekday: 2, name: 'Tuesday');

      final snapshot = await CloudBackupExportService.instance.buildSnapshot();

      expect(snapshot.checklists.map((c) => c.firestoreDocId), [
        'weekday_1',
        'weekday_2',
      ]);
      expect(snapshot.checklists.map((c) => c.weekday), [1, 2]);
      expect(snapshot.checklists.map((c) => c.sourceLocalId), [10, 11]);
    });

    test('maps checklist items with parent checklist weekday relationship', () async {
      await _insertChecklist(id: 10, weekday: 3, name: 'Wednesday');
      await _insertChecklistItem(
        id: 55,
        checklistId: 10,
        category: 'Papers',
        name: 'ID',
        position: 1,
        createdAt: '2026-03-01T00:00:00.000Z',
        updatedAt: '2026-03-01T00:00:00.000Z',
      );

      final snapshot = await CloudBackupExportService.instance.buildSnapshot();
      final item = snapshot.checklistItems.single;

      expect(item.firestoreDocId, 'item_55');
      expect(item.parentChecklistFirestoreDocId, 'weekday_3');
      expect(item.sourceLocalId, 55);
      expect(item.sourceChecklistLocalId, 10);
      expect(item.checklistWeekday, 3);
      expect(item.category, 'Papers');
      expect(item.name, 'ID');
      expect(item.position, 1);
      expect(item.createdAtLocal, '2026-03-01T00:00:00.000Z');
      expect(item.updatedAtLocal, '2026-03-01T00:00:00.000Z');
    });

    test('maps templates and template items with parent relationships', () async {
      await _insertTemplate(id: 20, name: 'Class Day Essentials');
      await _insertTemplateItem(
        id: 77,
        templateId: 20,
        category: 'Books',
        name: 'Notebook',
        position: 0,
      );

      final snapshot = await CloudBackupExportService.instance.buildSnapshot();

      final template = snapshot.templates.single;
      expect(template.firestoreDocId, 'tpl_20');
      expect(template.sourceLocalId, 20);
      expect(template.name, 'Class Day Essentials');

      final item = snapshot.templateItems.single;
      expect(item.firestoreDocId, 'titem_77');
      expect(item.parentTemplateFirestoreDocId, 'tpl_20');
      expect(item.sourceTemplateLocalId, 20);
      expect(item.sourceLocalId, 77);
    });

    test('includes non-demo daily entries and excludes demo entries', () async {
      await _insertChecklist(id: 10, weekday: 1, name: 'Monday');
      await _insertChecklistItem(id: 100, checklistId: 10, name: 'Real item');
      await _insertChecklistItem(id: 101, checklistId: 10, name: 'Demo item', position: 1);

      await _insertDailyEntry(
        id: 1,
        checklistDate: '2026-03-10',
        sourceItemId: 100,
        name: 'Real item',
        isDemo: 0,
      );
      await _insertDailyEntry(
        id: 2,
        checklistDate: '2026-03-10',
        sourceItemId: 101,
        name: 'Demo item',
        isDemo: 1,
      );

      final snapshot = await CloudBackupExportService.instance.buildSnapshot();

      expect(snapshot.dailyEntries.map((e) => e.sourceLocalId), [1]);
      expect(snapshot.dailyEntries.single.name, 'Real item');
      expect(snapshot.dailyEntries.single.isDemo, isFalse);
    });

    test('uses deterministic daily ID for positive source item IDs', () async {
      await _insertChecklist(id: 10, weekday: 1, name: 'Monday');
      await _insertChecklistItem(id: 42, checklistId: 10, name: 'Math book');
      await _insertDailyEntry(
        id: 5,
        checklistDate: '2026-03-10',
        sourceItemId: 42,
        isDemo: 0,
      );

      final snapshot = await CloudBackupExportService.instance.buildSnapshot();

      expect(snapshot.dailyEntries.single.firestoreDocId, 'day_20260310_src_42');
    });

    test('uses deterministic daily ID for null source item IDs', () async {
      await _insertDailyEntry(
        id: 6,
        checklistDate: '2026-03-11',
        sourceItemId: null,
        isDemo: 0,
      );

      final snapshot = await CloudBackupExportService.instance.buildSnapshot();

      expect(snapshot.dailyEntries.single.firestoreDocId, 'day_20260311_local_6');
    });

    test('empty database returns a valid empty snapshot', () async {
      final snapshot = await CloudBackupExportService.instance.buildSnapshot();

      expect(snapshot.backupId, 'guest_local_copy_v1');
      expect(snapshot.sourceProfile, 'local');
      expect(snapshot.schemaVersion, 3);
      expect(snapshot.mode, 'copy');
      expect(snapshot.categories, isEmpty);
      expect(snapshot.checklists, isEmpty);
      expect(snapshot.checklistItems, isEmpty);
      expect(snapshot.templates, isEmpty);
      expect(snapshot.templateItems, isEmpty);
      expect(snapshot.dailyEntries, isEmpty);
      expect(snapshot.totalSelectedRecordCount, 0);
      expect(snapshot.recordCountsByCollection, {
        'categories': 0,
        'checklists': 0,
        'checklistItems': 0,
        'templates': 0,
        'templateItems': 0,
        'dailyEntries': 0,
      });
    });

    test('detects invalid checklist item parent references', () async {
      await _insertChecklist(id: 10, weekday: 1, name: 'Monday');
      final db = await DatabaseService.instance.database;
      await db.execute('PRAGMA foreign_keys = OFF');
      try {
        await _insertChecklistItem(id: 50, checklistId: 999, name: 'Orphan');
      } finally {
        await db.execute('PRAGMA foreign_keys = ON');
      }

      await expectLater(
        CloudBackupExportService.instance.buildSnapshot(),
        throwsA(
          isA<CloudBackupExportException>().having(
            (e) => e.details.join('\n'),
            'details',
            contains('references missing checklist 999'),
          ),
        ),
      );
    });

    test('detects invalid template item parent references', () async {
      await _insertTemplate(id: 20, name: 'Template');
      final db = await DatabaseService.instance.database;
      await db.execute('PRAGMA foreign_keys = OFF');
      try {
        await _insertTemplateItem(id: 77, templateId: 999, name: 'Orphan');
      } finally {
        await db.execute('PRAGMA foreign_keys = ON');
      }

      await expectLater(
        CloudBackupExportService.instance.buildSnapshot(),
        throwsA(
          isA<CloudBackupExportException>().having(
            (e) => e.details.join('\n'),
            'details',
            contains('references missing template 999'),
          ),
        ),
      );
    });

    test('detects duplicate deterministic IDs', () async {
      final snapshot = CloudBackupSnapshot(
        backupId: 'guest_local_copy_v1',
        sourceProfile: 'local',
        schemaVersion: 3,
        mode: 'copy',
        categories: const [],
        checklists: const [],
        checklistItems: const [],
        templates: const [],
        templateItems: const [],
        dailyEntries: const [
          DailyEntryExportRecord(
            firestoreDocId: 'day_20260310_src_42',
            sourceLocalId: 1,
            checklistDate: '2026-03-10',
            sourceItemLocalId: 42,
            category: 'Books',
            name: 'A',
            position: 0,
            isCompleted: false,
            completedAtLocal: null,
            isDemo: false,
            createdAtLocal: '2026-01-01T00:00:00.000Z',
            updatedAtLocal: '2026-01-01T00:00:00.000Z',
          ),
          DailyEntryExportRecord(
            firestoreDocId: 'day_20260310_src_42',
            sourceLocalId: 2,
            checklistDate: '2026-03-10',
            sourceItemLocalId: 42,
            category: 'Books',
            name: 'B',
            position: 1,
            isCompleted: false,
            completedAtLocal: null,
            isDemo: false,
            createdAtLocal: '2026-01-01T00:00:00.000Z',
            updatedAtLocal: '2026-01-01T00:00:00.000Z',
          ),
        ],
      );

      expect(
        () => CloudBackupExportService.instance.validateSnapshotForTesting(snapshot),
        throwsA(
          isA<CloudBackupExportException>().having(
            (e) => e.details.join('\n'),
            'details',
            contains('Duplicate daily entry Firestore doc ID: day_20260310_src_42'),
          ),
        ),
      );
    });

    test('includes only user_id=local records', () async {
      await _insertCategory(id: 1, name: 'Local', nameNormalized: 'local', userId: 'local');
      await _insertCategory(id: 2, name: 'Other', nameNormalized: 'other', userId: 'other');

      await _insertChecklist(id: 10, weekday: 1, name: 'Local Monday', userId: 'local');
      await _insertChecklist(id: 20, weekday: 2, name: 'Other Tuesday', userId: 'other');

      await _insertChecklistItem(id: 100, checklistId: 10, name: 'Local item', userId: 'local');
      await _insertChecklistItem(id: 200, checklistId: 20, name: 'Other item', userId: 'other');

      await _insertTemplate(id: 30, name: 'Local template', userId: 'local');
      await _insertTemplate(id: 40, name: 'Other template', userId: 'other');

      await _insertTemplateItem(id: 300, templateId: 30, name: 'Local titem', userId: 'local');
      await _insertTemplateItem(id: 400, templateId: 40, name: 'Other titem', userId: 'other');

      await _insertDailyEntry(
        id: 1000,
        checklistDate: '2026-03-10',
        sourceItemId: 100,
        name: 'Local entry',
        userId: 'local',
        isDemo: 0,
      );
      await _insertDailyEntry(
        id: 2000,
        checklistDate: '2026-03-10',
        sourceItemId: 200,
        name: 'Other entry',
        userId: 'other',
        isDemo: 0,
      );

      final snapshot = await CloudBackupExportService.instance.buildSnapshot();

      expect(snapshot.categories.map((e) => e.sourceLocalId), [1]);
      expect(snapshot.checklists.map((e) => e.sourceLocalId), [10]);
      expect(snapshot.checklistItems.map((e) => e.sourceLocalId), [100]);
      expect(snapshot.templates.map((e) => e.sourceLocalId), [30]);
      expect(snapshot.templateItems.map((e) => e.sourceLocalId), [300]);
      expect(snapshot.dailyEntries.map((e) => e.sourceLocalId), [1000]);
      expect(snapshot.totalSelectedRecordCount, 6);
    });

    test('snapshot creation does not modify SQLite data', () async {
      await _insertCategory(id: 1, name: 'Books', nameNormalized: 'books');
      await _insertChecklist(id: 10, weekday: 1, name: 'Monday');
      await _insertChecklistItem(id: 100, checklistId: 10, name: 'Math book');
      await _insertTemplate(id: 20, name: 'Template');
      await _insertTemplateItem(id: 200, templateId: 20, name: 'Notebook');
      await _insertDailyEntry(
        id: 1000,
        checklistDate: '2026-03-10',
        sourceItemId: 100,
        name: 'Math book',
        isDemo: 0,
      );

      final before = await _readAllTables();
      await CloudBackupExportService.instance.buildSnapshot();
      final after = await _readAllTables();

      expect(after, before);
    });
  });
}

Future<void> _clearLocalData() async {
  final db = await DatabaseService.instance.database;
  await db.delete('daily_checklist_entries');
  await db.delete('checklist_items');
  await db.delete('checklists');
  await db.delete('template_items');
  await db.delete('templates');
  await db.delete('categories');
}

Future<void> _insertCategory({
  int id = 1,
  String name = 'Books',
  String nameNormalized = 'books',
  int position = 0,
  String userId = DatabaseService.localUserId,
  String createdAt = '2026-01-01T00:00:00.000Z',
  String updatedAt = '2026-01-01T00:00:00.000Z',
}) async {
  final db = await DatabaseService.instance.database;
  await db.insert('categories', {
    'id': id,
    'name': name,
    'name_normalized': nameNormalized,
    'position': position,
    'user_id': userId,
    'cloud_id': null,
    'created_at': createdAt,
    'updated_at': updatedAt,
  });
}

Future<void> _insertChecklist({
  required int id,
  required int weekday,
  String name = 'Checklist',
  String userId = DatabaseService.localUserId,
  String createdAt = '2026-01-01T00:00:00.000Z',
  String updatedAt = '2026-01-01T00:00:00.000Z',
}) async {
  final db = await DatabaseService.instance.database;
  await db.insert('checklists', {
    'id': id,
    'name': name,
    'weekday': weekday,
    'user_id': userId,
    'cloud_id': null,
    'created_at': createdAt,
    'updated_at': updatedAt,
  });
}

Future<void> _insertChecklistItem({
  required int id,
  required int checklistId,
  String category = 'Books',
  String name = 'Math book',
  int position = 0,
  String userId = DatabaseService.localUserId,
  String createdAt = '2026-01-01T00:00:00.000Z',
  String updatedAt = '2026-01-01T00:00:00.000Z',
}) async {
  final db = await DatabaseService.instance.database;
  await db.insert('checklist_items', {
    'id': id,
    'checklist_id': checklistId,
    'category': category,
    'name': name,
    'position': position,
    'user_id': userId,
    'cloud_id': null,
    'created_at': createdAt,
    'updated_at': updatedAt,
  });
}

Future<void> _insertTemplate({
  required int id,
  String name = 'Template',
  String userId = DatabaseService.localUserId,
  String createdAt = '2026-01-01T00:00:00.000Z',
  String updatedAt = '2026-01-01T00:00:00.000Z',
}) async {
  final db = await DatabaseService.instance.database;
  await db.insert('templates', {
    'id': id,
    'name': name,
    'user_id': userId,
    'cloud_id': null,
    'created_at': createdAt,
    'updated_at': updatedAt,
  });
}

Future<void> _insertTemplateItem({
  required int id,
  required int templateId,
  String category = 'Books',
  String name = 'Notebook',
  int position = 0,
  String userId = DatabaseService.localUserId,
  String createdAt = '2026-01-01T00:00:00.000Z',
  String updatedAt = '2026-01-01T00:00:00.000Z',
}) async {
  final db = await DatabaseService.instance.database;
  await db.insert('template_items', {
    'id': id,
    'template_id': templateId,
    'category': category,
    'name': name,
    'position': position,
    'user_id': userId,
    'cloud_id': null,
    'created_at': createdAt,
    'updated_at': updatedAt,
  });
}

Future<void> _insertDailyEntry({
  required int id,
  required String checklistDate,
  int? sourceItemId,
  String category = 'Books',
  String name = 'Math book',
  int position = 0,
  int isCompleted = 0,
  String? completedAt,
  int isDemo = 0,
  String userId = DatabaseService.localUserId,
  String createdAt = '2026-01-01T00:00:00.000Z',
  String updatedAt = '2026-01-01T00:00:00.000Z',
}) async {
  final db = await DatabaseService.instance.database;
  await db.insert('daily_checklist_entries', {
    'id': id,
    'checklist_date': checklistDate,
    'source_item_id': sourceItemId,
    'category': category,
    'name': name,
    'position': position,
    'is_completed': isCompleted,
    'completed_at': completedAt,
    'is_demo': isDemo,
    'user_id': userId,
    'cloud_id': null,
    'created_at': createdAt,
    'updated_at': updatedAt,
  });
}

Future<Map<String, List<Map<String, Object?>>>> _readAllTables() async {
  final db = await DatabaseService.instance.database;
  Future<List<Map<String, Object?>>> rows(String table) =>
      db.query(table, orderBy: 'id ASC');
  return {
    'categories': await rows('categories'),
    'checklists': await rows('checklists'),
    'checklist_items': await rows('checklist_items'),
    'templates': await rows('templates'),
    'template_items': await rows('template_items'),
    'daily_checklist_entries': await rows('daily_checklist_entries'),
  };
}

