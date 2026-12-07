import 'package:flutter/foundation.dart' hide Category;
import 'package:sqflite/sqflite.dart';

import '../models/category.dart';
import '../models/model_utils.dart';
import 'database_service.dart';

enum CategoryDeleteMode { move, deleteItems }

class CategoryImpact {
  const CategoryImpact({required this.checklistItems, required this.templateItems});

  final int checklistItems;
  final int templateItems;

  int get total => checklistItems + templateItems;
}

class CategoryService {
  CategoryService._();

  static final CategoryService instance = CategoryService._();

  Future<void> Function()? _afterMutation;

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
      debugPrint('CategoryService: post-mutation hook failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  String get _user => DatabaseService.localUserId;

  Future<Database> get _db => DatabaseService.instance.database;

  static String normalizeName(String name) {
    return name.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String normalizeKey(String name) {
    return normalizeName(name).toLowerCase();
  }

  Future<List<Category>> getCategories() async {
    final db = await _db;
    final rows = await db.query(
      'categories',
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'position ASC, id ASC',
    );
    return rows.map(Category.fromMap).toList();
  }

  Future<Category?> getCategoryById(int id) async {
    final db = await _db;
    final rows = await db.query(
      'categories',
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, _user],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Category.fromMap(rows.first);
  }

  Future<Category> createCategory(String name) async {
    final normalized = normalizeName(name);
    if (normalized.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Category name cannot be empty');
    }

    final db = await _db;
    final now = DateTime.now().toUtc();
    final key = normalizeKey(normalized);

    return db.transaction((txn) async {
      await _ensureUnique(txn, key);
      final maxRows = await txn.rawQuery(
        'SELECT MAX(position) AS max_position FROM categories WHERE user_id = ?',
        [_user],
      );
      final maxPosition = maxRows.first['max_position'] as int?;
      final position = (maxPosition ?? -1) + 1;

      final id = await txn.insert('categories', {
        'name': normalized,
        'name_normalized': key,
        'position': position,
        'user_id': _user,
        'cloud_id': null,
        'created_at': timestampString(now),
        'updated_at': timestampString(now),
      });

      return Category(
        id: id,
        name: normalized,
        nameNormalized: key,
        position: position,
        userId: _user,
        createdAt: now,
        updatedAt: now,
      );
    });
  }

  Future<Category> renameCategory(int categoryId, String newName) async {
    final normalized = normalizeName(newName);
    if (normalized.isEmpty) {
      throw ArgumentError.value(newName, 'name', 'Category name cannot be empty');
    }

    final db = await _db;
    final now = DateTime.now().toUtc();
    final key = normalizeKey(normalized);

    final result = await db.transaction((txn) async {
      final existing = await _getCategoryByIdTxn(txn, categoryId);
      if (existing == null) {
        throw StateError('Category not found');
      }

      if (existing.nameNormalized == key) {
        if (existing.name == normalized) return existing;
        // Same normalized name, only casing/spacing display change - allowed if no other category owns key.
      }

      await _ensureUnique(txn, key, excludingId: categoryId);

      await txn.update(
        'categories',
        {
          'name': normalized,
          'name_normalized': key,
          'updated_at': timestampString(now),
        },
        where: 'id = ? AND user_id = ?',
        whereArgs: [categoryId, _user],
      );

      // Update live category text; preserve historical daily_checklist_entries.
      await txn.update(
        'checklist_items',
        {'category': normalized, 'updated_at': timestampString(now)},
        where: 'user_id = ? AND category = ?',
        whereArgs: [_user, existing.name],
      );
      // Also catch any legacy case/spacing variants in live tables.
      await _updateLiveCategoryVariants(txn, existing.name, normalized, now);

      return existing.copyWith(
        name: normalized,
        nameNormalized: key,
        updatedAt: now,
      );
    });
    await _notifyMutation();
    return result;
  }

  Future<CategoryImpact> getCategoryImpact(int categoryId) async {
    final db = await _db;
    final category = await getCategoryById(categoryId);
    if (category == null) return const CategoryImpact(checklistItems: 0, templateItems: 0);

    final checklistRows = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM checklist_items WHERE user_id = ? AND category = ?',
      [_user, category.name],
    );
    final templateRows = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM template_items WHERE user_id = ? AND category = ?',
      [_user, category.name],
    );
    return CategoryImpact(
      checklistItems: intValue(checklistRows.first['total'] ?? 0),
      templateItems: intValue(templateRows.first['total'] ?? 0),
    );
  }

  Future<void> deleteCategory(
    int categoryId, {
    required CategoryDeleteMode mode,
    int? targetCategoryId,
  }) async {
    final db = await _db;
    final now = DateTime.now().toUtc();

    await db.transaction((txn) async {
      final categories = await _getCategoriesTxn(txn);
      if (categories.length <= 1) {
        throw StateError('Cannot delete the final remaining category.');
      }

      final category = categories.where((c) => c.id == categoryId).firstOrNull;
      if (category == null) {
        throw StateError('Category not found');
      }

      if (mode == CategoryDeleteMode.move) {
        if (targetCategoryId == null || targetCategoryId == categoryId) {
          throw ArgumentError('A different target category is required.');
        }
        final target = categories.where((c) => c.id == targetCategoryId).firstOrNull;
        if (target == null) {
          throw StateError('Target category not found');
        }
        await _moveLiveItems(txn, from: category.name, to: target.name, now: now);
      } else {
        await txn.delete(
          'checklist_items',
          where: 'user_id = ? AND category = ?',
          whereArgs: [_user, category.name],
        );
        await txn.delete(
          'template_items',
          where: 'user_id = ? AND category = ?',
          whereArgs: [_user, category.name],
        );
      }

      await txn.delete(
        'categories',
        where: 'id = ? AND user_id = ?',
        whereArgs: [categoryId, _user],
      );

      // Compact positions
      final remaining = await _getCategoriesTxn(txn);
      for (var i = 0; i < remaining.length; i++) {
        if (remaining[i].position != i) {
          await txn.update(
            'categories',
            {'position': i, 'updated_at': timestampString(now)},
            where: 'id = ? AND user_id = ?',
            whereArgs: [remaining[i].id, _user],
          );
        }
      }
    });
    await _notifyMutation();
  }

  Future<void> _moveLiveItems(
    DatabaseExecutor txn, {
    required String from,
    required String to,
    required DateTime now,
  }) async {
    // Checklist items: per checklist, append moved items after target max position, preserving moved order.
    final checklistIdRows = await txn.rawQuery(
      '''
      SELECT DISTINCT checklist_id AS id FROM checklist_items
      WHERE user_id = ? AND category = ?
      ''',
      [_user, from],
    );
    for (final row in checklistIdRows) {
      final checklistId = intValue(row['id']);
      final maxRows = await txn.rawQuery(
        '''
        SELECT MAX(position) AS max_position FROM checklist_items
        WHERE user_id = ? AND checklist_id = ? AND category = ?
        ''',
        [_user, checklistId, to],
      );
      var nextPos = (maxRows.first['max_position'] as int? ?? -1) + 1;
      final itemsToMove = await txn.query(
        'checklist_items',
        columns: ['id'],
        where: 'user_id = ? AND checklist_id = ? AND category = ?',
        whereArgs: [_user, checklistId, from],
        orderBy: 'position ASC, id ASC',
      );
      for (final itemRow in itemsToMove) {
        await txn.update(
          'checklist_items',
          {
            'category': to,
            'position': nextPos++,
            'updated_at': timestampString(now),
          },
          where: 'id = ? AND user_id = ?',
          whereArgs: [itemRow['id'], _user],
        );
      }
    }

    // Template items: per template
    final templateIdRows = await txn.rawQuery(
      '''
      SELECT DISTINCT template_id AS id FROM template_items
      WHERE user_id = ? AND category = ?
      ''',
      [_user, from],
    );
    for (final row in templateIdRows) {
      final templateId = intValue(row['id']);
      final maxRows = await txn.rawQuery(
        '''
        SELECT MAX(position) AS max_position FROM template_items
        WHERE user_id = ? AND template_id = ? AND category = ?
        ''',
        [_user, templateId, to],
      );
      var nextPos = (maxRows.first['max_position'] as int? ?? -1) + 1;
      final itemsToMove = await txn.query(
        'template_items',
        columns: ['id'],
        where: 'user_id = ? AND template_id = ? AND category = ?',
        whereArgs: [_user, templateId, from],
        orderBy: 'position ASC, id ASC',
      );
      for (final itemRow in itemsToMove) {
        await txn.update(
          'template_items',
          {
            'category': to,
            'position': nextPos++,
            'updated_at': timestampString(now),
          },
          where: 'id = ? AND user_id = ?',
          whereArgs: [itemRow['id'], _user],
        );
      }
    }

    // Catch any remaining variants (shouldn't exist) - no-op in normal case.
    await _updateLiveCategoryVariants(txn, from, to, now);
  }

  Future<void> _updateLiveCategoryVariants(
    DatabaseExecutor txn,
    String from,
    String to,
    DateTime now,
  ) async {
    // Update any remaining rows whose category matches by normalized key.
    // This is defensive; primary updates use exact name.
    final fromKey = normalizeKey(from);
    final checklistRows = await txn.query(
      'checklist_items',
      columns: ['id', 'category'],
      where: 'user_id = ?',
      whereArgs: [_user],
    );
    for (final row in checklistRows) {
      final cat = row['category'] as String;
      if (cat != to && normalizeKey(cat) == fromKey) {
        await txn.update(
          'checklist_items',
          {'category': to, 'updated_at': timestampString(now)},
          where: 'id = ? AND user_id = ?',
          whereArgs: [row['id'], _user],
        );
      }
    }
    final templateRows = await txn.query(
      'template_items',
      columns: ['id', 'category'],
      where: 'user_id = ?',
      whereArgs: [_user],
    );
    for (final row in templateRows) {
      final cat = row['category'] as String;
      if (cat != to && normalizeKey(cat) == fromKey) {
        await txn.update(
          'template_items',
          {'category': to, 'updated_at': timestampString(now)},
          where: 'id = ? AND user_id = ?',
          whereArgs: [row['id'], _user],
        );
      }
    }
  }

  Future<void> _ensureUnique(
    DatabaseExecutor txn,
    String normalizedKey, {
    int? excludingId,
  }) async {
    final rows = await txn.query(
      'categories',
      columns: ['id'],
      where: excludingId == null
          ? 'user_id = ? AND name_normalized = ?'
          : 'user_id = ? AND name_normalized = ? AND id != ?',
      whereArgs: excludingId == null
          ? [_user, normalizedKey]
          : [_user, normalizedKey, excludingId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      throw StateError('A category with this name already exists.');
    }
  }

  Future<Category?> _getCategoryByIdTxn(DatabaseExecutor txn, int id) async {
    final rows = await txn.query(
      'categories',
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, _user],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Category.fromMap(rows.first);
  }

  Future<List<Category>> _getCategoriesTxn(DatabaseExecutor txn) async {
    final rows = await txn.query(
      'categories',
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'position ASC, id ASC',
    );
    return rows.map(Category.fromMap).toList();
  }
}
