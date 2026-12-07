import 'package:sqflite/sqflite.dart';

import '../models/model_utils.dart';
import '../models/statistics_summary.dart';
import 'category_service.dart';
import 'checklist_service.dart';
import 'database_service.dart';

class StatisticsService {
  StatisticsService._();

  static final StatisticsService instance = StatisticsService._();

  String get _user => DatabaseService.localUserId;

  Future<Database> get _db => DatabaseService.instance.database;

  Future<StatisticsSummary> getSummary({DateTime? now}) async {
    final generatedAt = now ?? DateTime.now();
    final today = dateOnly(generatedAt);
    final rangeEnd = today.subtract(const Duration(days: 1));
    final rangeStart = today.subtract(const Duration(days: 30));

    final db = await _db;
    final todayChecklist = await ChecklistService.instance.getDayChecklist(
      today,
    );

    final totalChecklists = await _count(db, 'checklists');
    final totalChecklistItems = await _count(db, 'checklist_items');
    final totalTemplates = await _count(db, 'templates');
    final totalSnapshotEntries = await _count(db, 'daily_checklist_entries');

    final dailyRows = await db.rawQuery(
      '''
      SELECT checklist_date,
             COUNT(*) AS scheduled,
             SUM(is_completed) AS completed
      FROM daily_checklist_entries
      WHERE user_id = ?
        AND checklist_date >= ?
        AND checklist_date < ?
      GROUP BY checklist_date
      ORDER BY checklist_date ASC
      ''',
      [_user, dateOnlyString(rangeStart), dateOnlyString(today)],
    );

    final dailyStats = dailyRows.map((row) {
      return DailyStatistics(
        date: parseDateOnly(row['checklist_date']),
        scheduled: intValue(row['scheduled']),
        completed: intValue(row['completed'] ?? 0),
      );
    }).toList();

    var last30Scheduled = 0;
    var last30Completed = 0;
    for (final day in dailyStats) {
      last30Scheduled += day.scheduled;
      last30Completed += day.completed;
    }

    final forgottenRows = await db.rawQuery(
      '''
      SELECT category,
             MIN(name) AS name,
             COUNT(*) AS scheduled,
             SUM(is_completed) AS completed,
             COUNT(*) - SUM(is_completed) AS missed
      FROM daily_checklist_entries
      WHERE user_id = ?
        AND checklist_date >= ?
        AND checklist_date < ?
      GROUP BY category, name COLLATE NOCASE
      HAVING COUNT(*) > SUM(is_completed)
      ORDER BY missed DESC, scheduled DESC, name ASC
      LIMIT 5
      ''',
      [_user, dateOnlyString(rangeStart), dateOnlyString(today)],
    );

    final mostForgotten = forgottenRows.map((row) {
      return ForgottenItemStatistics(
        name: row['name'] as String,
        category: row['category'] as String,
        scheduled: intValue(row['scheduled']),
        completed: intValue(row['completed'] ?? 0),
        missed: intValue(row['missed'] ?? 0),
      );
    }).toList();

    final categorySchedule = <String, int>{};
    final categoryCompleted = <String, int>{};
    final categoryDisplay = <String, String>{};
    for (final item in todayChecklist.items) {
      final category = item.item.category;
      final key = CategoryService.normalizeKey(category);
      categoryDisplay[key] = category;
      categorySchedule[key] = (categorySchedule[key] ?? 0) + 1;
      if (item.isCompleted) {
        categoryCompleted[key] = (categoryCompleted[key] ?? 0) + 1;
      }
    }

    final categories = await CategoryService.instance.getCategories();
    final orderedKeys = <String>[
      for (final c in categories)
        if ((categorySchedule[CategoryService.normalizeKey(c.name)] ?? 0) > 0)
          CategoryService.normalizeKey(c.name),
      for (final key in categorySchedule.keys)
        if (!categories.any((c) => CategoryService.normalizeKey(c.name) == key))
          key,
    ];

    final todayCategories = orderedKeys
        .map(
          (key) => CategoryStatistics(
            category: categoryDisplay[key] ?? key,
            scheduled: categorySchedule[key] ?? 0,
            completed: categoryCompleted[key] ?? 0,
          ),
        )
        .toList();

    return StatisticsSummary(
      generatedAt: generatedAt,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
      totalChecklists: totalChecklists,
      totalChecklistItems: totalChecklistItems,
      totalTemplates: totalTemplates,
      totalSnapshotEntries: totalSnapshotEntries,
      todayScheduled: todayChecklist.items.length,
      todayCompleted: todayChecklist.completedCount,
      last30Scheduled: last30Scheduled,
      last30Completed: last30Completed,
      last30Days: dailyStats,
      mostForgotten: mostForgotten,
      todayCategories: todayCategories,
    );
  }

  Future<int> _count(Database db, String table) async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM $table WHERE user_id = ?',
      [_user],
    );
    return intValue(rows.first['total'] ?? 0);
  }
}
