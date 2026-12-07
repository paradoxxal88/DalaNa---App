import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../models/model_utils.dart';
import '../models/template.dart';
import '../models/template_item.dart';
import 'category_service.dart';
import 'database_service.dart';

class TemplateService {
  TemplateService._();

  static final TemplateService instance = TemplateService._();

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
      debugPrint('TemplateService: post-mutation hook failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  String get _user => DatabaseService.localUserId;

  Future<Database> get _db => DatabaseService.instance.database;

  Future<List<Template>> getTemplates() async {
    final db = await _db;
    final templateRows = await db.query(
      'templates',
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'id ASC',
    );
    final itemRows = await db.query(
      'template_items',
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'position ASC, id ASC',
    );

    final categories = await CategoryService.instance.getCategories();
    final categoryOrder = <String, int>{
      for (var i = 0; i < categories.length; i++)
        CategoryService.normalizeKey(categories[i].name): i,
    };

    final itemsByTemplate = <int, List<TemplateItem>>{};
    for (final row in itemRows) {
      final item = TemplateItem.fromMap(row);
      itemsByTemplate.putIfAbsent(item.templateId, () => []).add(item);
    }

    for (final items in itemsByTemplate.values) {
      items.sort((a, b) {
        final aOrder = categoryOrder[CategoryService.normalizeKey(a.category)] ?? 9999;
        final bOrder = categoryOrder[CategoryService.normalizeKey(b.category)] ?? 9999;
        if (aOrder != bOrder) return aOrder.compareTo(bOrder);
        if (a.position != b.position) return a.position.compareTo(b.position);
        return a.id.compareTo(b.id);
      });
    }

    return templateRows.map((row) {
      return Template.fromMap(
        row,
        items: itemsByTemplate[intValue(row['id'])] ?? const [],
      );
    }).toList();
  }

  Future<Template?> getTemplate(int templateId) async {
    final db = await _db;
    final templateRows = await db.query(
      'templates',
      where: 'id = ? AND user_id = ?',
      whereArgs: [templateId, _user],
      limit: 1,
    );
    if (templateRows.isEmpty) return null;

    final itemRows = await db.query(
      'template_items',
      where: 'template_id = ? AND user_id = ?',
      whereArgs: [templateId, _user],
      orderBy: 'position ASC, id ASC',
    );

    final categories = await CategoryService.instance.getCategories();
    final categoryOrder = <String, int>{
      for (var i = 0; i < categories.length; i++)
        CategoryService.normalizeKey(categories[i].name): i,
    };
    final items = itemRows.map(TemplateItem.fromMap).toList()
      ..sort((a, b) {
        final aOrder = categoryOrder[CategoryService.normalizeKey(a.category)] ?? 9999;
        final bOrder = categoryOrder[CategoryService.normalizeKey(b.category)] ?? 9999;
        if (aOrder != bOrder) return aOrder.compareTo(bOrder);
        if (a.position != b.position) return a.position.compareTo(b.position);
        return a.id.compareTo(b.id);
      });

    return Template.fromMap(templateRows.first, items: items);
  }

  Future<Template?> getTemplateByName(String name) async {
    final db = await _db;
    final rows = await db.query(
      'templates',
      where: 'name = ? AND user_id = ?',
      whereArgs: [name.trim(), _user],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return getTemplate(intValue(rows.first['id']));
  }

  Future<bool> addTemplate(String name, Map<String, List<String>> items) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;

    final existing = await getTemplateByName(trimmed);
    if (existing != null) return false;

    final db = await _db;
    final now = DateTime.now().toUtc();

    await db.transaction((txn) async {
      final templateId = await txn.insert('templates', {
        'name': trimmed,
        'user_id': _user,
        'cloud_id': null,
        'created_at': timestampString(now),
        'updated_at': timestampString(now),
      });

      await _insertTemplateItems(
        txn,
        templateId: templateId,
        items: items,
        now: now,
      );
    });

    return true;
  }

  Future<bool> updateTemplate(
    int templateId,
    String name,
    Map<String, List<String>> items,
  ) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;

    final db = await _db;
    final duplicateRows = await db.query(
      'templates',
      columns: ['id'],
      where: 'user_id = ? AND name = ? AND id != ?',
      whereArgs: [_user, trimmed, templateId],
      limit: 1,
    );
    if (duplicateRows.isNotEmpty) return false;

    final now = DateTime.now().toUtc();
    await db.transaction((txn) async {
      final updated = await txn.update(
        'templates',
        {'name': trimmed, 'updated_at': timestampString(now)},
        where: 'id = ? AND user_id = ?',
        whereArgs: [templateId, _user],
      );
      if (updated == 0) {
        throw StateError('Template not found');
      }

      await txn.delete(
        'template_items',
        where: 'template_id = ? AND user_id = ?',
        whereArgs: [templateId, _user],
      );

      await _insertTemplateItems(
        txn,
        templateId: templateId,
        items: items,
        now: now,
      );
    });

    return true;
  }

  Future<void> deleteTemplate(int templateId) async {
    final db = await _db;
    await db.delete(
      'templates',
      where: 'id = ? AND user_id = ?',
      whereArgs: [templateId, _user],
    );
  }

  Future<bool> applyTemplate({
    required int checklistId,
    required int templateId,
    required bool replace,
  }) async {
    final template = await getTemplate(templateId);
    if (template == null) return false;

    final db = await _db;
    final now = DateTime.now().toUtc();
    final categories = await CategoryService.instance.getCategories();
    final categoryNamesByKey = <String, String>{
      for (final c in categories) CategoryService.normalizeKey(c.name): c.name,
    };

    await db.transaction((txn) async {
      if (replace) {
        await txn.delete(
          'checklist_items',
          where: 'checklist_id = ? AND user_id = ?',
          whereArgs: [checklistId, _user],
        );
      }

      final existingRows = await txn.query(
        'checklist_items',
        columns: ['category', 'name'],
        where: 'checklist_id = ? AND user_id = ?',
        whereArgs: [checklistId, _user],
      );
      final existingByCategory = <String, Set<String>>{};
      for (final row in existingRows) {
        final category = row['category'] as String;
        final key = CategoryService.normalizeKey(category);
        existingByCategory.putIfAbsent(key, () => {}).add(row['name'] as String);
      }

      final positionByCategory = <String, int>{};
      for (final item in template.items) {
        final key = CategoryService.normalizeKey(item.category);
        if (positionByCategory.containsKey(key)) continue;
        final resolvedName = categoryNamesByKey[key] ?? CategoryService.normalizeName(item.category);
        final maxRows = await txn.rawQuery(
          '''
          SELECT MAX(position) AS max_position
          FROM checklist_items
          WHERE checklist_id = ? AND category = ? AND user_id = ?
          ''',
          [checklistId, resolvedName, _user],
        );
        positionByCategory[key] = (maxRows.first['max_position'] as int? ?? -1) + 1;
      }

      for (final templateItem in template.items) {
        final key = CategoryService.normalizeKey(templateItem.category);
        final resolvedName = categoryNamesByKey[key] ?? CategoryService.normalizeName(templateItem.category);
        final existingNames = existingByCategory.putIfAbsent(key, () => {});
        if (existingNames.contains(templateItem.name)) continue;

        final position = positionByCategory[key] ?? 0;
        await txn.insert('checklist_items', {
          'checklist_id': checklistId,
          'category': resolvedName,
          'name': templateItem.name,
          'position': position,
          'user_id': _user,
          'cloud_id': null,
          'created_at': timestampString(now),
          'updated_at': timestampString(now),
        });
        existingNames.add(templateItem.name);
        positionByCategory[key] = position + 1;
      }
    });

    await _notifyMutation();
    return true;
  }

  Future<void> _insertTemplateItems(
    DatabaseExecutor txn, {
    required int templateId,
    required Map<String, List<String>> items,
    required DateTime now,
  }) async {
    final categoryRows = await txn.query(
      'categories',
      columns: ['name', 'name_normalized'],
      where: 'user_id = ?',
      whereArgs: [_user],
      orderBy: 'position ASC, id ASC',
    );
    final canonicalByKey = <String, String>{
      for (final row in categoryRows)
        row['name_normalized'] as String: row['name'] as String,
    };

    // Insert in category order, then any unknown categories at end (defensive).
    final orderedKeys = <String>[];
    final seen = <String>{};
    for (final row in categoryRows) {
      final key = row['name_normalized'] as String;
      orderedKeys.add(key);
      seen.add(key);
    }
    for (final entry in items.entries) {
      final key = CategoryService.normalizeKey(entry.key);
      if (key.isEmpty || seen.contains(key)) continue;
      orderedKeys.add(key);
      seen.add(key);
    }

    for (final key in orderedKeys) {
      final canonicalName = canonicalByKey[key];
      // Find matching input entry by normalized key
      final inputEntry = items.entries.where(
        (e) => CategoryService.normalizeKey(e.key) == key,
      ).firstOrNull;
      final categoryItems = inputEntry?.value ?? const <String>[];
      final resolvedName = canonicalName ?? CategoryService.normalizeName(inputEntry?.key ?? key);
      for (var position = 0; position < categoryItems.length; position++) {
        final name = categoryItems[position].trim();
        if (name.isEmpty) continue;
        await txn.insert('template_items', {
          'template_id': templateId,
          'category': resolvedName,
          'name': name,
          'position': position,
          'user_id': _user,
          'cloud_id': null,
          'created_at': timestampString(now),
          'updated_at': timestampString(now),
        });
      }
    }
  }
}
