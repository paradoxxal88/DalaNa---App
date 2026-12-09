import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../models/cloud_backup_snapshot.dart';
import 'database_service.dart';

class CloudBackupExportService {
  CloudBackupExportService._();

  static final CloudBackupExportService instance =
      CloudBackupExportService._();

  static const String backupId = CloudBackupSnapshot.expectedBackupId;
  static const String sourceProfile = CloudBackupSnapshot.expectedSourceProfile;
  static const int schemaVersion = CloudBackupSnapshot.expectedSchemaVersion;
  static const String mode = CloudBackupSnapshot.expectedMode;

  Future<Database> get _db => DatabaseService.instance.database;

  /// Builds a read-only, immutable export snapshot for the fixed local profile.
  ///
  /// Uses a single SQLite read transaction for consistency. Does not mutate any
  /// local data and does not call checklist snapshot-sync methods.
  Future<CloudBackupSnapshot> buildSnapshot() async {
    final db = await _db;

    late final List<Map<String, Object?>> categoryRows;
    late final List<Map<String, Object?>> checklistRows;
    late final List<Map<String, Object?>> checklistItemRows;
    late final List<Map<String, Object?>> templateRows;
    late final List<Map<String, Object?>> templateItemRows;
    late final List<Map<String, Object?>> dailyEntryRows;

    await db.transaction((txn) async {
      categoryRows = await txn.query(
        'categories',
        where: 'user_id = ?',
        whereArgs: const [DatabaseService.localUserId],
        orderBy: 'position ASC, id ASC',
      );
      checklistRows = await txn.query(
        'checklists',
        where: 'user_id = ?',
        whereArgs: const [DatabaseService.localUserId],
        orderBy: 'weekday ASC, id ASC',
      );
      checklistItemRows = await txn.query(
        'checklist_items',
        where: 'user_id = ?',
        whereArgs: const [DatabaseService.localUserId],
        orderBy: 'checklist_id ASC, position ASC, id ASC',
      );
      templateRows = await txn.query(
        'templates',
        where: 'user_id = ?',
        whereArgs: const [DatabaseService.localUserId],
        orderBy: 'created_at ASC, id ASC',
      );
      templateItemRows = await txn.query(
        'template_items',
        where: 'user_id = ?',
        whereArgs: const [DatabaseService.localUserId],
        orderBy: 'template_id ASC, position ASC, id ASC',
      );
      dailyEntryRows = await txn.query(
        'daily_checklist_entries',
        where: 'user_id = ? AND is_demo = 0',
        whereArgs: const [DatabaseService.localUserId],
        orderBy: 'checklist_date ASC, position ASC, id ASC',
      );
    });

    final snapshot = _mapSnapshot(
      categoryRows: categoryRows,
      checklistRows: checklistRows,
      checklistItemRows: checklistItemRows,
      templateRows: templateRows,
      templateItemRows: templateItemRows,
      dailyEntryRows: dailyEntryRows,
    );

    _validate(snapshot);
    return snapshot;
  }

  CloudBackupSnapshot _mapSnapshot({
    required List<Map<String, Object?>> categoryRows,
    required List<Map<String, Object?>> checklistRows,
    required List<Map<String, Object?>> checklistItemRows,
    required List<Map<String, Object?>> templateRows,
    required List<Map<String, Object?>> templateItemRows,
    required List<Map<String, Object?>> dailyEntryRows,
  }) {
    final categories = categoryRows.map(_mapCategory).toList(growable: false);
    final checklists = checklistRows.map(_mapChecklist).toList(growable: false);

    final weekdayByChecklistId = <int, int>{
      for (final checklist in checklists) checklist.sourceLocalId: checklist.weekday,
    };

    final checklistItems = checklistItemRows
        .map((row) => _mapChecklistItem(row, weekdayByChecklistId))
        .toList(growable: false);
    final templates = templateRows.map(_mapTemplate).toList(growable: false);

    final templateIds = <int>{
      for (final template in templates) template.sourceLocalId,
    };
    final templateItems = templateItemRows
        .map((row) => _mapTemplateItem(row, templateIds))
        .toList(growable: false);
    final dailyEntries = dailyEntryRows.map(_mapDailyEntry).toList(growable: false);

    return CloudBackupSnapshot(
      backupId: backupId,
      sourceProfile: sourceProfile,
      schemaVersion: schemaVersion,
      mode: mode,
      categories: categories,
      checklists: checklists,
      checklistItems: checklistItems,
      templates: templates,
      templateItems: templateItems,
      dailyEntries: dailyEntries,
    );
  }

  CategoryExportRecord _mapCategory(Map<String, Object?> row) {
    final sourceLocalId = _readInt(row, 'id');
    return CategoryExportRecord(
      firestoreDocId: 'cat_$sourceLocalId',
      sourceLocalId: sourceLocalId,
      name: _readString(row, 'name'),
      nameNormalized: _readString(row, 'name_normalized'),
      position: _readInt(row, 'position'),
      createdAtLocal: _readString(row, 'created_at'),
      updatedAtLocal: _readString(row, 'updated_at'),
    );
  }

  ChecklistExportRecord _mapChecklist(Map<String, Object?> row) {
    final sourceLocalId = _readInt(row, 'id');
    final weekday = _readInt(row, 'weekday');
    return ChecklistExportRecord(
      firestoreDocId: 'weekday_$weekday',
      sourceLocalId: sourceLocalId,
      name: _readString(row, 'name'),
      weekday: weekday,
      createdAtLocal: _readString(row, 'created_at'),
      updatedAtLocal: _readString(row, 'updated_at'),
    );
  }

  ChecklistItemExportRecord _mapChecklistItem(
    Map<String, Object?> row,
    Map<int, int> weekdayByChecklistId,
  ) {
    final sourceLocalId = _readInt(row, 'id');
    final sourceChecklistLocalId = _readInt(row, 'checklist_id');
    final checklistWeekday = weekdayByChecklistId[sourceChecklistLocalId];
    // If parent is missing, keep a sentinel weekday (-1) so validation reports it
    // clearly instead of silently discarding the record.
    final resolvedWeekday = checklistWeekday ?? -1;
    final parentDocId = checklistWeekday == null
        ? 'weekday_missing_$sourceChecklistLocalId'
        : 'weekday_$checklistWeekday';

    return ChecklistItemExportRecord(
      firestoreDocId: 'item_$sourceLocalId',
      parentChecklistFirestoreDocId: parentDocId,
      sourceLocalId: sourceLocalId,
      sourceChecklistLocalId: sourceChecklistLocalId,
      checklistWeekday: resolvedWeekday,
      category: _readString(row, 'category'),
      name: _readString(row, 'name'),
      position: _readInt(row, 'position'),
      createdAtLocal: _readString(row, 'created_at'),
      updatedAtLocal: _readString(row, 'updated_at'),
    );
  }

  TemplateExportRecord _mapTemplate(Map<String, Object?> row) {
    final sourceLocalId = _readInt(row, 'id');
    return TemplateExportRecord(
      firestoreDocId: 'tpl_$sourceLocalId',
      sourceLocalId: sourceLocalId,
      name: _readString(row, 'name'),
      createdAtLocal: _readString(row, 'created_at'),
      updatedAtLocal: _readString(row, 'updated_at'),
    );
  }

  TemplateItemExportRecord _mapTemplateItem(
    Map<String, Object?> row,
    Set<int> templateIds,
  ) {
    final sourceLocalId = _readInt(row, 'id');
    final sourceTemplateLocalId = _readInt(row, 'template_id');
    final parentExists = templateIds.contains(sourceTemplateLocalId);

    return TemplateItemExportRecord(
      firestoreDocId: 'titem_$sourceLocalId',
      parentTemplateFirestoreDocId: parentExists
          ? 'tpl_$sourceTemplateLocalId'
          : 'tpl_missing_$sourceTemplateLocalId',
      sourceLocalId: sourceLocalId,
      sourceTemplateLocalId: sourceTemplateLocalId,
      category: _readString(row, 'category'),
      name: _readString(row, 'name'),
      position: _readInt(row, 'position'),
      createdAtLocal: _readString(row, 'created_at'),
      updatedAtLocal: _readString(row, 'updated_at'),
    );
  }

  DailyEntryExportRecord _mapDailyEntry(Map<String, Object?> row) {
    final sourceLocalId = _readInt(row, 'id');
    final checklistDate = _readString(row, 'checklist_date');
    final sourceItemLocalId = _readNullableInt(row, 'source_item_id');
    final datePart = checklistDate.replaceAll('-', '');
    final hasSourceItem = sourceItemLocalId != null && sourceItemLocalId > 0;
    final firestoreDocId = hasSourceItem
        ? 'day_${datePart}_src_$sourceItemLocalId'
        : 'day_${datePart}_local_$sourceLocalId';

    return DailyEntryExportRecord(
      firestoreDocId: firestoreDocId,
      sourceLocalId: sourceLocalId,
      checklistDate: checklistDate,
      sourceItemLocalId: sourceItemLocalId,
      category: _readString(row, 'category'),
      name: _readString(row, 'name'),
      position: _readInt(row, 'position'),
      isCompleted: _readInt(row, 'is_completed') != 0,
      completedAtLocal: _readNullableString(row, 'completed_at'),
      isDemo: _readInt(row, 'is_demo') != 0,
      createdAtLocal: _readString(row, 'created_at'),
      updatedAtLocal: _readString(row, 'updated_at'),
    );
  }

  @visibleForTesting
  void validateSnapshotForTesting(CloudBackupSnapshot snapshot) => _validate(snapshot);

  void _validate(CloudBackupSnapshot snapshot) {
    final errors = <String>[];

    if (snapshot.backupId != backupId) {
      errors.add('Invalid backupId: ${snapshot.backupId}');
    }
    if (snapshot.sourceProfile != sourceProfile) {
      errors.add('Invalid sourceProfile: ${snapshot.sourceProfile}');
    }
    if (snapshot.schemaVersion != schemaVersion) {
      errors.add('Invalid schemaVersion: ${snapshot.schemaVersion}');
    }
    if (snapshot.mode != mode) {
      errors.add('Invalid mode: ${snapshot.mode}');
    }

    _validateCategories(snapshot.categories, errors);
    _validateChecklists(snapshot.checklists, errors);
    _validateChecklistItems(snapshot, errors);
    _validateTemplates(snapshot.templates, errors);
    _validateTemplateItems(snapshot, errors);
    _validateDailyEntries(snapshot.dailyEntries, errors);

    if (errors.isNotEmpty) {
      throw CloudBackupExportException(
        'Local backup snapshot validation failed.',
        details: errors,
      );
    }
  }

  void _validateCategories(List<CategoryExportRecord> records, List<String> errors) {
    final ids = <String>{};
    final localIds = <int>{};
    for (final record in records) {
      if (record.sourceLocalId <= 0) {
        errors.add('Category has invalid sourceLocalId: ${record.sourceLocalId}');
      }
      if (!localIds.add(record.sourceLocalId)) {
        errors.add('Duplicate category sourceLocalId: ${record.sourceLocalId}');
      }
      final expectedDocId = 'cat_${record.sourceLocalId}';
      if (record.firestoreDocId != expectedDocId) {
        errors.add('Category ${record.sourceLocalId} has invalid doc ID: ${record.firestoreDocId}');
      }
      if (!ids.add(record.firestoreDocId)) {
        errors.add('Duplicate category Firestore doc ID: ${record.firestoreDocId}');
      }
      if (record.name.trim().isEmpty) {
        errors.add('Category ${record.sourceLocalId} has empty name');
      }
      if (record.nameNormalized.trim().isEmpty) {
        errors.add('Category ${record.sourceLocalId} has empty nameNormalized');
      }
      if (record.createdAtLocal.trim().isEmpty || record.updatedAtLocal.trim().isEmpty) {
        errors.add('Category ${record.sourceLocalId} has missing timestamps');
      }
    }
  }

  void _validateChecklists(List<ChecklistExportRecord> records, List<String> errors) {
    final ids = <String>{};
    final localIds = <int>{};
    final weekdays = <int>{};
    for (final record in records) {
      if (record.sourceLocalId <= 0) {
        errors.add('Checklist has invalid sourceLocalId: ${record.sourceLocalId}');
      }
      if (!localIds.add(record.sourceLocalId)) {
        errors.add('Duplicate checklist sourceLocalId: ${record.sourceLocalId}');
      }
      if (record.weekday < 1 || record.weekday > 6) {
        errors.add('Checklist ${record.sourceLocalId} has invalid weekday: ${record.weekday}');
      }
      if (!weekdays.add(record.weekday)) {
        errors.add('Duplicate checklist weekday: ${record.weekday}');
      }
      final expectedDocId = 'weekday_${record.weekday}';
      if (record.firestoreDocId != expectedDocId) {
        errors.add('Checklist ${record.sourceLocalId} has invalid doc ID: ${record.firestoreDocId}');
      }
      if (!ids.add(record.firestoreDocId)) {
        errors.add('Duplicate checklist Firestore doc ID: ${record.firestoreDocId}');
      }
      if (record.name.trim().isEmpty) {
        errors.add('Checklist ${record.sourceLocalId} has empty name');
      }
      if (record.createdAtLocal.trim().isEmpty || record.updatedAtLocal.trim().isEmpty) {
        errors.add('Checklist ${record.sourceLocalId} has missing timestamps');
      }
    }
  }

  void _validateChecklistItems(CloudBackupSnapshot snapshot, List<String> errors) {
    final checklistIds = snapshot.checklists.map((c) => c.sourceLocalId).toSet();
    final weekdayByChecklistId = <int, int>{
      for (final c in snapshot.checklists) c.sourceLocalId: c.weekday,
    };
    final idsByParent = <String, Set<String>>{};
    final localIds = <int>{};

    for (final record in snapshot.checklistItems) {
      if (record.sourceLocalId <= 0) {
        errors.add('Checklist item has invalid sourceLocalId: ${record.sourceLocalId}');
      }
      if (!localIds.add(record.sourceLocalId)) {
        errors.add('Duplicate checklist item sourceLocalId: ${record.sourceLocalId}');
      }
      if (!checklistIds.contains(record.sourceChecklistLocalId)) {
        errors.add(
          'Checklist item ${record.sourceLocalId} references missing checklist ${record.sourceChecklistLocalId}',
        );
      }
      final expectedWeekday = weekdayByChecklistId[record.sourceChecklistLocalId];
      if (expectedWeekday == null) {
        errors.add(
          'Checklist item ${record.sourceLocalId} has unresolved parent weekday for checklist ${record.sourceChecklistLocalId}',
        );
      } else {
        if (record.checklistWeekday != expectedWeekday) {
          errors.add(
            'Checklist item ${record.sourceLocalId} weekday mismatch: ${record.checklistWeekday} != $expectedWeekday',
          );
        }
        final expectedParentDocId = 'weekday_$expectedWeekday';
        if (record.parentChecklistFirestoreDocId != expectedParentDocId) {
          errors.add(
            'Checklist item ${record.sourceLocalId} has invalid parent doc ID: ${record.parentChecklistFirestoreDocId}',
          );
        }
      }
      final expectedDocId = 'item_${record.sourceLocalId}';
      if (record.firestoreDocId != expectedDocId) {
        errors.add('Checklist item ${record.sourceLocalId} has invalid doc ID: ${record.firestoreDocId}');
      }
      final parentKey = record.parentChecklistFirestoreDocId;
      final siblings = idsByParent.putIfAbsent(parentKey, () => <String>{});
      if (!siblings.add(record.firestoreDocId)) {
        errors.add(
          'Duplicate checklist item Firestore doc ID ${record.firestoreDocId} under $parentKey',
        );
      }
      if (record.category.trim().isEmpty) {
        errors.add('Checklist item ${record.sourceLocalId} has empty category');
      }
      if (record.name.trim().isEmpty) {
        errors.add('Checklist item ${record.sourceLocalId} has empty name');
      }
      if (record.createdAtLocal.trim().isEmpty || record.updatedAtLocal.trim().isEmpty) {
        errors.add('Checklist item ${record.sourceLocalId} has missing timestamps');
      }
    }
  }

  void _validateTemplates(List<TemplateExportRecord> records, List<String> errors) {
    final ids = <String>{};
    final localIds = <int>{};
    for (final record in records) {
      if (record.sourceLocalId <= 0) {
        errors.add('Template has invalid sourceLocalId: ${record.sourceLocalId}');
      }
      if (!localIds.add(record.sourceLocalId)) {
        errors.add('Duplicate template sourceLocalId: ${record.sourceLocalId}');
      }
      final expectedDocId = 'tpl_${record.sourceLocalId}';
      if (record.firestoreDocId != expectedDocId) {
        errors.add('Template ${record.sourceLocalId} has invalid doc ID: ${record.firestoreDocId}');
      }
      if (!ids.add(record.firestoreDocId)) {
        errors.add('Duplicate template Firestore doc ID: ${record.firestoreDocId}');
      }
      if (record.name.trim().isEmpty) {
        errors.add('Template ${record.sourceLocalId} has empty name');
      }
      if (record.createdAtLocal.trim().isEmpty || record.updatedAtLocal.trim().isEmpty) {
        errors.add('Template ${record.sourceLocalId} has missing timestamps');
      }
    }
  }

  void _validateTemplateItems(CloudBackupSnapshot snapshot, List<String> errors) {
    final templateIds = snapshot.templates.map((t) => t.sourceLocalId).toSet();
    final idsByParent = <String, Set<String>>{};
    final localIds = <int>{};

    for (final record in snapshot.templateItems) {
      if (record.sourceLocalId <= 0) {
        errors.add('Template item has invalid sourceLocalId: ${record.sourceLocalId}');
      }
      if (!localIds.add(record.sourceLocalId)) {
        errors.add('Duplicate template item sourceLocalId: ${record.sourceLocalId}');
      }
      if (!templateIds.contains(record.sourceTemplateLocalId)) {
        errors.add(
          'Template item ${record.sourceLocalId} references missing template ${record.sourceTemplateLocalId}',
        );
      }
      final expectedParentDocId = 'tpl_${record.sourceTemplateLocalId}';
      if (templateIds.contains(record.sourceTemplateLocalId) &&
          record.parentTemplateFirestoreDocId != expectedParentDocId) {
        errors.add(
          'Template item ${record.sourceLocalId} has invalid parent doc ID: ${record.parentTemplateFirestoreDocId}',
        );
      }
      final expectedDocId = 'titem_${record.sourceLocalId}';
      if (record.firestoreDocId != expectedDocId) {
        errors.add('Template item ${record.sourceLocalId} has invalid doc ID: ${record.firestoreDocId}');
      }
      final parentKey = record.parentTemplateFirestoreDocId;
      final siblings = idsByParent.putIfAbsent(parentKey, () => <String>{});
      if (!siblings.add(record.firestoreDocId)) {
        errors.add(
          'Duplicate template item Firestore doc ID ${record.firestoreDocId} under $parentKey',
        );
      }
      if (record.category.trim().isEmpty) {
        errors.add('Template item ${record.sourceLocalId} has empty category');
      }
      if (record.name.trim().isEmpty) {
        errors.add('Template item ${record.sourceLocalId} has empty name');
      }
      if (record.createdAtLocal.trim().isEmpty || record.updatedAtLocal.trim().isEmpty) {
        errors.add('Template item ${record.sourceLocalId} has missing timestamps');
      }
    }
  }

  void _validateDailyEntries(List<DailyEntryExportRecord> records, List<String> errors) {
    final ids = <String>{};
    final localIds = <int>{};
    final datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

    for (final record in records) {
      if (record.sourceLocalId <= 0) {
        errors.add('Daily entry has invalid sourceLocalId: ${record.sourceLocalId}');
      }
      if (!localIds.add(record.sourceLocalId)) {
        errors.add('Duplicate daily entry sourceLocalId: ${record.sourceLocalId}');
      }
      if (!datePattern.hasMatch(record.checklistDate)) {
        errors.add('Daily entry ${record.sourceLocalId} has invalid checklistDate: ${record.checklistDate}');
      }
      final datePart = record.checklistDate.replaceAll('-', '');
      final hasSourceItem = record.sourceItemLocalId != null && record.sourceItemLocalId! > 0;
      final expectedDocId = hasSourceItem
          ? 'day_${datePart}_src_${record.sourceItemLocalId}'
          : 'day_${datePart}_local_${record.sourceLocalId}';
      if (record.firestoreDocId != expectedDocId) {
        errors.add('Daily entry ${record.sourceLocalId} has invalid doc ID: ${record.firestoreDocId}');
      }
      if (!ids.add(record.firestoreDocId)) {
        errors.add('Duplicate daily entry Firestore doc ID: ${record.firestoreDocId}');
      }
      if (record.category.trim().isEmpty) {
        errors.add('Daily entry ${record.sourceLocalId} has empty category');
      }
      if (record.name.trim().isEmpty) {
        errors.add('Daily entry ${record.sourceLocalId} has empty name');
      }
      if (record.isDemo) {
        errors.add('Daily entry ${record.sourceLocalId} is demo and must be excluded');
      }
      if (record.createdAtLocal.trim().isEmpty || record.updatedAtLocal.trim().isEmpty) {
        errors.add('Daily entry ${record.sourceLocalId} has missing timestamps');
      }
      // completedAtLocal is nullable by design.
    }
  }

  int _readInt(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    throw CloudBackupExportException('Expected int for $key but got ${value.runtimeType}');
  }

  int? _readNullableInt(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    throw CloudBackupExportException('Expected nullable int for $key but got ${value.runtimeType}');
  }

  String _readString(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value is String) return value;
    throw CloudBackupExportException('Expected string for $key but got ${value.runtimeType}');
  }

  String? _readNullableString(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value == null) return null;
    if (value is String) return value;
    throw CloudBackupExportException('Expected nullable string for $key but got ${value.runtimeType}');
  }
}
