import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../models/checklist_item.dart';
import '../models/model_utils.dart';
import 'database_service.dart';

class DemoDataService {
  DemoDataService._();

  static final DemoDataService instance = DemoDataService._();

  static const String demoMarkerColumn = 'is_demo';

  String get _user => DatabaseService.localUserId;

  Future<Database> get _db => DatabaseService.instance.database;

  /// Inserts realistic demo snapshot rows for the previous [days] days,
  /// excluding today. Only Monday-Saturday dates are seeded. Existing demo rows
  /// are removed first so seeding is idempotent. Real user rows
  /// (`is_demo = 0`) are never modified or deleted.
  Future<int> seedDemoData({DateTime? now, int days = 30}) async {
    final db = await _db;
    final today = dateOnly(now ?? DateTime.now());
    final start = today.subtract(Duration(days: days));
    final random = Random(20260412);

    final checklistRows = await db.query(
      'checklists',
      where: 'user_id = ?',
      whereArgs: [_user],
    );
    final checklistIdByWeekday = <int, int>{
      for (final row in checklistRows)
        intValue(row['weekday']): intValue(row['id']),
    };

    final itemRows = await db.query(
      'checklist_items',
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'checklist_id ASC, category ASC, position ASC, id ASC',
    );
    final itemsByChecklistId = <int, List<ChecklistItem>>{};
    for (final row in itemRows) {
      final item = ChecklistItem.fromMap(row);
      itemsByChecklistId.putIfAbsent(item.checklistId, () => []).add(item);
    }

    var inserted = 0;

    await db.transaction((txn) async {
      await txn.delete(
        'daily_checklist_entries',
        where: 'user_id = ? AND is_demo = 1',
        whereArgs: [_user],
      );

      final existingRealRows = await txn.query(
        'daily_checklist_entries',
        columns: ['checklist_date', 'source_item_id'],
        where:
            'user_id = ? AND is_demo = 0 AND checklist_date >= ? AND checklist_date < ?',
        whereArgs: [_user, dateOnlyString(start), dateOnlyString(today)],
      );
      final existingRealKeys = <String>{
        for (final row in existingRealRows)
          '${row['checklist_date']}:${row['source_item_id']}',
      };

      for (var offset = 0; offset < days; offset++) {
        final date = start.add(Duration(days: offset));
        if (!date.isBefore(today)) continue;
        if (date.weekday == DateTime.sunday) continue;

        final checklistId = checklistIdByWeekday[date.weekday];
        if (checklistId == null) continue;
        final items = itemsByChecklistId[checklistId] ?? const <ChecklistItem>[];
        if (items.isEmpty) continue;

        final dayIndex = offset;
        final baseRate = _baseCompletionRate(dayIndex);
        final forgottenName = _forgottenItemName(items, dayIndex);

        for (final item in items) {
          final key = '${dateOnlyString(date)}:${item.id}';
          if (existingRealKeys.contains(key)) continue;

          var completionChance = baseRate;
          if (item.name.toLowerCase() == forgottenName.toLowerCase()) {
            completionChance -= 0.45;
          }
          if (item.category == 'Equipment') {
            completionChance -= 0.08;
          }
          completionChance = completionChance.clamp(0.15, 0.98);

          final isCompleted = random.nextDouble() < completionChance;
          final createdAt = DateTime.utc(
            date.year,
            date.month,
            date.day,
            6,
            0,
          ).add(Duration(minutes: random.nextInt(120)));
          final completedAt = isCompleted
              ? createdAt.add(Duration(minutes: 30 + random.nextInt(600)))
              : null;
          final updatedAt = completedAt ?? createdAt;

          await txn.insert(
            'daily_checklist_entries',
            {
              'checklist_date': dateOnlyString(date),
              'source_item_id': item.id,
              'category': item.category,
              'name': item.name,
              'position': item.position,
              'is_completed': boolToInt(isCompleted),
              'completed_at': completedAt == null
                  ? null
                  : timestampString(completedAt),
              'user_id': _user,
              'cloud_id': null,
              'created_at': timestampString(createdAt),
              'updated_at': timestampString(updatedAt),
              'is_demo': 1,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          inserted++;
        }
      }
    });

    return inserted;
  }

  /// Deletes only demo rows (`is_demo = 1`) for the local user. Real user data
  /// is untouched.
  Future<int> clearDemoData() async {
    final db = await _db;
    return db.delete(
      'daily_checklist_entries',
      where: 'user_id = ? AND is_demo = 1',
      whereArgs: [_user],
    );
  }

  Future<bool> hasDemoData() async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT 1
      FROM daily_checklist_entries
      WHERE user_id = ? AND is_demo = 1
      LIMIT 1
      ''',
      [_user],
    );
    return rows.isNotEmpty;
  }

  double _baseCompletionRate(int dayIndex) {
    // Creates a realistic wave over 30 days while keeping recent days populated.
    final wave = (dayIndex % 7) / 6.0; // 0..1
    final trend = dayIndex / 29.0; // earlier -> later
    final rate = 0.55 + (wave * 0.20) + (trend * 0.15);
    return rate.clamp(0.45, 0.92);
  }

  String _forgottenItemName(List<ChecklistItem> items, int dayIndex) {
    if (items.isEmpty) return '';
    // Rotate among a few candidates to create varied "most forgotten" results.
    final candidates = items
        .where((item) => item.category != 'Books' || items.length < 3)
        .toList();
    final pool = candidates.isEmpty ? items : candidates;
    return pool[dayIndex % pool.length].name;
  }
}
