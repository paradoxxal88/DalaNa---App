import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../models/checklist.dart';
import '../models/checklist_item.dart';
import '../models/daily_checklist_entry.dart';
import '../models/model_utils.dart';
import 'category_service.dart';
import 'database_service.dart';

class ChecklistService {
  ChecklistService._();

  static final ChecklistService instance = ChecklistService._();

  static const List<int> weekdays = [1, 2, 3, 4, 5, 6];
  static const List<String> weekdayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  Future<void> Function()? _afterMutation;

  /// Registers a callback invoked after successful checklist mutations.
  ///
  /// Used by app wiring to refresh cached widget data. Kept as a callback to
  /// avoid a service import cycle.
  void setMutationListener(Future<void> Function()? listener) {
    _afterMutation = listener;
  }

  @visibleForTesting
  void resetMutationListenerForTesting() {
    _afterMutation = null;
  }

  Future<void> _notifyMutation() async {
    final listener = _afterMutation;
    if (listener == null) return;
    try {
      await listener();
    } catch (error, stackTrace) {
      debugPrint('ChecklistService: post-mutation hook failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  String get _user => DatabaseService.localUserId;

  Future<Database> get _db => DatabaseService.instance.database;

  Future<List<Checklist>> getChecklists() async {
    final db = await _db;
    final rows = await db.query(
      'checklists',
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'weekday ASC',
    );
    return rows.map(Checklist.fromMap).toList();
  }

  Future<Checklist?> getChecklistForWeekday(int weekday) async {
    if (weekday < 1 || weekday > 6) return null;

    final db = await _db;
    final rows = await db.query(
      'checklists',
      where: 'user_id = ? AND weekday = ?',
      whereArgs: [_user, weekday],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Checklist.fromMap(rows.first);
  }

  Future<Checklist> ensureChecklistForWeekday(int weekday) async {
    final existing = await getChecklistForWeekday(weekday);
    if (existing != null) return existing;

    return createChecklist(name: weekdayNames[weekday - 1], weekday: weekday);
  }

  Future<Checklist> createChecklist({
    required String name,
    required int weekday,
  }) async {
    if (weekday < 1 || weekday > 6) {
      throw ArgumentError.value(weekday, 'weekday', 'Must be 1-6');
    }

    final db = await _db;
    final now = DateTime.now().toUtc();
    final id = await db.insert('checklists', {
      'name': name.trim(),
      'weekday': weekday,
      'user_id': _user,
      'cloud_id': null,
      'created_at': timestampString(now),
      'updated_at': timestampString(now),
    });

    final checklist = Checklist(
      id: id,
      name: name.trim(),
      weekday: weekday,
      userId: _user,
      createdAt: now,
      updatedAt: now,
    );
    await _notifyMutation();
    return checklist;
  }

  Future<void> renameChecklist(int checklistId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    final db = await _db;
    await db.update(
      'checklists',
      {'name': trimmed, 'updated_at': timestampString(DateTime.now().toUtc())},
      where: 'id = ? AND user_id = ?',
      whereArgs: [checklistId, _user],
    );
  }

  Future<void> deleteChecklist(int checklistId) async {
    final db = await _db;
    final count = await db.delete(
      'checklists',
      where: 'id = ? AND user_id = ?',
      whereArgs: [checklistId, _user],
    );
    if (count > 0) {
      await _notifyMutation();
    }
  }

  Future<List<ChecklistItem>> getChecklistItems(int checklistId) async {
    final db = await _db;
    final rows = await db.query(
      'checklist_items',
      where: 'checklist_id = ? AND user_id = ?',
      whereArgs: [checklistId, _user],
      orderBy: 'position ASC, id ASC',
    );
    final items = rows.map(ChecklistItem.fromMap).toList();
    return _sortByCategoryOrder(items);
  }

  Future<List<ChecklistItem>> _sortByCategoryOrder(
    List<ChecklistItem> items,
  ) async {
    final categories = await CategoryService.instance.getCategories();
    final order = <String, int>{
      for (var i = 0; i < categories.length; i++)
        CategoryService.normalizeKey(categories[i].name): i,
    };
    items.sort((a, b) {
      final ao = order[CategoryService.normalizeKey(a.category)] ?? 9999;
      final bo = order[CategoryService.normalizeKey(b.category)] ?? 9999;
      if (ao != bo) return ao.compareTo(bo);
      if (a.position != b.position) return a.position.compareTo(b.position);
      return a.id.compareTo(b.id);
    });
    return items;
  }

  Future<List<ChecklistWithItems>> getWeeklyChecklists() async {
    final db = await _db;
    final checklistRows = await db.query(
      'checklists',
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'weekday ASC',
    );
    final itemRows = await db.query(
      'checklist_items',
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'position ASC, id ASC',
    );

    final categories = await CategoryService.instance.getCategories();
    final order = <String, int>{
      for (var i = 0; i < categories.length; i++)
        CategoryService.normalizeKey(categories[i].name): i,
    };

    final itemsByChecklist = <int, List<ChecklistItem>>{};
    for (final row in itemRows) {
      final item = ChecklistItem.fromMap(row);
      itemsByChecklist.putIfAbsent(item.checklistId, () => []).add(item);
    }

    for (final items in itemsByChecklist.values) {
      items.sort((a, b) {
        final ao = order[CategoryService.normalizeKey(a.category)] ?? 9999;
        final bo = order[CategoryService.normalizeKey(b.category)] ?? 9999;
        if (ao != bo) return ao.compareTo(bo);
        if (a.position != b.position) return a.position.compareTo(b.position);
        return a.id.compareTo(b.id);
      });
    }

    return checklistRows.map((row) {
      final checklist = Checklist.fromMap(row);
      return ChecklistWithItems(
        checklist: checklist,
        items: itemsByChecklist[checklist.id] ?? const [],
      );
    }).toList();
  }

  Future<ChecklistItem> addItem({
    required int checklistId,
    required String category,
    required String name,
    int? position,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Item name cannot be empty');
    }

    final db = await _db;
    final now = DateTime.now().toUtc();

    return db.transaction((txn) async {
      final maxRows = await txn.rawQuery(
        '''
        SELECT MAX(position) AS max_position
        FROM checklist_items
        WHERE checklist_id = ? AND category = ? AND user_id = ?
        ''',
        [checklistId, category, _user],
      );
      final maxPosition = maxRows.first['max_position'] as int?;
      final targetPosition = position ?? ((maxPosition ?? -1) + 1);

      if (position != null) {
        await txn.rawUpdate(
          '''
          UPDATE checklist_items
          SET position = position + 1,
              updated_at = ?
          WHERE checklist_id = ?
            AND category = ?
            AND user_id = ?
            AND position >= ?
          ''',
          [timestampString(now), checklistId, category, _user, targetPosition],
        );
      }

      final id = await txn.insert('checklist_items', {
        'checklist_id': checklistId,
        'category': category,
        'name': trimmed,
        'position': targetPosition,
        'user_id': _user,
        'cloud_id': null,
        'created_at': timestampString(now),
        'updated_at': timestampString(now),
      });

      return ChecklistItem(
        id: id,
        checklistId: checklistId,
        category: category,
        name: trimmed,
        position: targetPosition,
        userId: _user,
        createdAt: now,
        updatedAt: now,
      );
    }).then((item) async {
      await _notifyMutation();
      return item;
    });
  }

  Future<void> updateItem(int itemId, {String? category, String? name}) async {
    final db = await _db;
    final rows = await db.query(
      'checklist_items',
      where: 'id = ? AND user_id = ?',
      whereArgs: [itemId, _user],
      limit: 1,
    );
    if (rows.isEmpty) return;

    final current = ChecklistItem.fromMap(rows.first);
    final nextName = name?.trim();
    final updates = <String, Object?>{
      'name': nextName == null || nextName.isEmpty ? current.name : nextName,
      'updated_at': timestampString(DateTime.now().toUtc()),
    };

    if (category != null && category != current.category) {
      final maxRows = await db.rawQuery(
        '''
        SELECT MAX(position) AS max_position
        FROM checklist_items
        WHERE checklist_id = ? AND category = ? AND user_id = ?
        ''',
        [current.checklistId, category, _user],
      );
      final maxPosition = maxRows.first['max_position'] as int?;
      updates['category'] = category;
      updates['position'] = (maxPosition ?? -1) + 1;
    }

    final count = await db.update(
      'checklist_items',
      updates,
      where: 'id = ? AND user_id = ?',
      whereArgs: [itemId, _user],
    );
    if (count > 0) {
      await _notifyMutation();
    }
  }

  Future<void> deleteItem(int itemId) async {
    final db = await _db;
    final count = await db.delete(
      'checklist_items',
      where: 'id = ? AND user_id = ?',
      whereArgs: [itemId, _user],
    );
    if (count > 0) {
      await _notifyMutation();
    }
  }

  Future<void> reorderItems({
    required int checklistId,
    required String category,
    required List<int> orderedItemIds,
  }) async {
    final db = await _db;
    final now = timestampString(DateTime.now().toUtc());

    await db.transaction((txn) async {
      for (var position = 0; position < orderedItemIds.length; position++) {
        await txn.update(
          'checklist_items',
          {'position': position, 'updated_at': now},
          where: '''
            id = ? AND checklist_id = ? AND category = ? AND user_id = ?
          ''',
          whereArgs: [orderedItemIds[position], checklistId, category, _user],
        );
      }
    });
    if (orderedItemIds.isNotEmpty) {
      await _notifyMutation();
    }
  }

  Future<DayChecklist> getDayChecklist(DateTime date) async {
    final day = dateOnly(date);
    final weekday = day.weekday;

    if (weekday < 1 || weekday > 6) {
      return _emptyDayChecklist(day);
    }

    final checklist = await ensureChecklistForWeekday(weekday);
    final items = await getChecklistItems(checklist.id);
    await _syncSnapshotForDate(day, items);

    return _buildDayChecklist(day: day, checklist: checklist, items: items);
  }

  /// Returns a read-only projection of the checklist for [date].
  ///
  /// Unlike [getDayChecklist], this never creates a missing weekday checklist
  /// and never creates or refreshes daily snapshot rows. If no checklist exists
  /// for the weekday, an empty projection is returned. If the checklist exists
  /// but no snapshot entries exist yet, the live checklist items are returned
  /// with their completion state defaulting to false.
  Future<DayChecklist> getDayChecklistForDisplay(DateTime date) async {
    final day = dateOnly(date);
    final weekday = day.weekday;

    if (weekday < 1 || weekday > 6) {
      return _emptyDayChecklist(day);
    }

    final checklist = await getChecklistForWeekday(weekday);
    if (checklist == null) {
      return _emptyDayChecklist(day);
    }

    final items = await getChecklistItems(checklist.id);
    return _buildDayChecklist(day: day, checklist: checklist, items: items);
  }

  DayChecklist _emptyDayChecklist(DateTime day) {
    return DayChecklist(date: day, checklist: null, items: const []);
  }

  Future<DayChecklist> _buildDayChecklist({
    required DateTime day,
    required Checklist checklist,
    required List<ChecklistItem> items,
  }) async {
    final entries = await getEntriesForDate(day);
    final entriesBySource = <int, DailyChecklistEntry>{};
    for (final entry in entries) {
      final sourceId = entry.sourceItemId;
      if (sourceId != null) {
        entriesBySource[sourceId] = entry;
      }
    }

    return DayChecklist(
      date: day,
      checklist: checklist,
      items: items
          .map(
            (item) => DayChecklistItem(
              item: item,
              isCompleted: entriesBySource[item.id]?.isCompleted ?? false,
            ),
          )
          .toList(),
    );
  }

  Future<List<DailyChecklistEntry>> getEntriesForDate(DateTime date) async {
    final db = await _db;
    final rows = await db.query(
      'daily_checklist_entries',
      where: 'user_id = ? AND checklist_date = ?',
      whereArgs: [_user, dateOnlyString(date)],
      orderBy: 'category ASC, position ASC, id ASC',
    );
    return rows.map(DailyChecklistEntry.fromMap).toList();
  }

  Future<void> setItemCompleted({
    required DateTime date,
    required ChecklistItem item,
    required bool isCompleted,
  }) async {
    final db = await _db;
    final day = dateOnly(date);
    final now = DateTime.now().toUtc();

    await db.transaction((txn) async {
      final rows = await txn.query(
        'daily_checklist_entries',
        columns: ['id'],
        where: '''
          user_id = ? AND checklist_date = ? AND source_item_id = ?
        ''',
        whereArgs: [_user, dateOnlyString(day), item.id],
        limit: 1,
      );

      if (rows.isEmpty) {
        await txn.insert('daily_checklist_entries', {
          'checklist_date': dateOnlyString(day),
          'source_item_id': item.id,
          'category': item.category,
          'name': item.name,
          'position': item.position,
          'is_completed': boolToInt(isCompleted),
          'completed_at': isCompleted ? timestampString(now) : null,
          'user_id': _user,
          'cloud_id': null,
          'created_at': timestampString(now),
          'updated_at': timestampString(now),
          'is_demo': 0,
        });
        return;
      }

      await txn.update(
        'daily_checklist_entries',
        {
          'is_completed': boolToInt(isCompleted),
          'completed_at': isCompleted ? timestampString(now) : null,
          'updated_at': timestampString(now),
        },
        where: 'id = ? AND user_id = ?',
        whereArgs: [rows.first['id'], _user],
      );
    });
    await _notifyMutation();
  }

  Future<void> _syncSnapshotForDate(
    DateTime date,
    List<ChecklistItem> items,
  ) async {
    final day = dateOnly(date);
    final today = dateOnly(DateTime.now());
    if (day.isBefore(today)) return;

    final db = await _db;
    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'daily_checklist_entries',
        where: 'user_id = ? AND checklist_date = ?',
        whereArgs: [_user, dateOnlyString(day)],
      );

      final existingBySource = <int, DailyChecklistEntry>{};
      for (final row in existingRows) {
        final entry = DailyChecklistEntry.fromMap(row);
        final sourceId = entry.sourceItemId;
        if (sourceId != null) {
          existingBySource[sourceId] = entry;
        }
      }

      final now = DateTime.now().toUtc();
      for (final item in items) {
        final existing = existingBySource[item.id];

        if (existing == null) {
          await txn.insert('daily_checklist_entries', {
            'checklist_date': dateOnlyString(day),
            'source_item_id': item.id,
            'category': item.category,
            'name': item.name,
            'position': item.position,
            'is_completed': 0,
            'completed_at': null,
            'user_id': _user,
            'cloud_id': null,
            'created_at': timestampString(now),
            'updated_at': timestampString(now),
            'is_demo': 0,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          continue;
        }

        if (existing.category != item.category ||
            existing.name != item.name ||
            existing.position != item.position) {
          await txn.update(
            'daily_checklist_entries',
            {
              'category': item.category,
              'name': item.name,
              'position': item.position,
              'updated_at': timestampString(now),
            },
            where: 'id = ? AND user_id = ?',
            whereArgs: [existing.id, _user],
          );
        }
      }
    });
  }

  Future<DailyChecklistEntry?> getEntryForItem({
    required DateTime date,
    required int sourceItemId,
  }) async {
    final db = await _db;
    final rows = await db.query(
      'daily_checklist_entries',
      where: '''
        user_id = ? AND checklist_date = ? AND source_item_id = ?
      ''',
      whereArgs: [_user, dateOnlyString(date), sourceItemId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DailyChecklistEntry.fromMap(rows.first);
  }

  bool isValidWeekday(int weekday) {
    return weekday >= 1 && weekday <= 6;
  }
}
