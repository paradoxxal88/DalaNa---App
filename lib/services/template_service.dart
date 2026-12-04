import 'package:sqflite/sqflite.dart';

import '../models/app_categories.dart';
import '../models/model_utils.dart';
import '../models/template.dart';
import '../models/template_item.dart';
import 'database_service.dart';

class TemplateService {
  TemplateService._();

  static final TemplateService instance = TemplateService._();

  static const List<String> categories = AppCategories.values;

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
      orderBy: 'category ASC, position ASC, id ASC',
    );

    final itemsByTemplate = <int, List<TemplateItem>>{};
    for (final row in itemRows) {
      final item = TemplateItem.fromMap(row);
      itemsByTemplate.putIfAbsent(item.templateId, () => []).add(item);
    }

    return templateRows.map((row) {
      final template = Template.fromMap(
        row,
        items: itemsByTemplate[intValue(row['id'])] ?? const [],
      );
      return template;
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
      orderBy: 'category ASC, position ASC, id ASC',
    );

    return Template.fromMap(
      templateRows.first,
      items: itemRows.map(TemplateItem.fromMap).toList(),
    );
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
        final name = row['name'] as String;
        existingByCategory.putIfAbsent(category, () => {}).add(name);
      }

      final positionByCategory = <String, int>{};
      for (final category in categories) {
        final maxRows = await txn.rawQuery(
          '''
          SELECT MAX(position) AS max_position
          FROM checklist_items
          WHERE checklist_id = ? AND category = ? AND user_id = ?
          ''',
          [checklistId, category, _user],
        );
        final maxPosition = maxRows.first['max_position'] as int?;
        positionByCategory[category] = (maxPosition ?? -1) + 1;
      }

      for (final templateItem in template.items) {
        final category = templateItem.category;
        final existingNames = existingByCategory.putIfAbsent(
          category,
          () => {},
        );
        if (existingNames.contains(templateItem.name)) continue;

        final position = positionByCategory[category] ?? 0;
        await txn.insert('checklist_items', {
          'checklist_id': checklistId,
          'category': category,
          'name': templateItem.name,
          'position': position,
          'user_id': _user,
          'cloud_id': null,
          'created_at': timestampString(now),
          'updated_at': timestampString(now),
        });
        existingNames.add(templateItem.name);
        positionByCategory[category] = position + 1;
      }
    });

    return true;
  }

  Future<void> _insertTemplateItems(
    DatabaseExecutor txn, {
    required int templateId,
    required Map<String, List<String>> items,
    required DateTime now,
  }) async {
    for (final category in categories) {
      final categoryItems = items[category] ?? const <String>[];
      for (var position = 0; position < categoryItems.length; position++) {
        final name = categoryItems[position].trim();
        if (name.isEmpty) continue;

        await txn.insert('template_items', {
          'template_id': templateId,
          'category': category,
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
