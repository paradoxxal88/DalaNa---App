import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/app_categories.dart';
import 'database_factory.dart';

class DatabaseService {
  DatabaseService._();

  static final DatabaseService instance = DatabaseService._();

  static const String databaseName = 'dalana.db';
  static const int databaseVersion = 3;
  static const String localUserId = 'local';

  Database? _database;
  Future<Database>? _opening;
  DatabaseFactory? _factoryOverride;
  String? _pathOverride;

  Future<Database> get database {
    final existing = _database;
    if (existing != null) return Future.value(existing);

    return _opening ??= _openDatabase();
  }

  Future<void> init({DatabaseFactory? factory, String? path}) async {
    _factoryOverride = factory;
    _pathOverride = path;
    await database;
  }

  Future<void> close() async {
    final db = _database;
    _database = null;
    _opening = null;
    if (db != null) {
      await db.close();
    }
  }

  Future<void> resetForTesting() async {
    await close();
    _factoryOverride = null;
    _pathOverride = null;
  }

  Future<Database> _openDatabase() async {
    final factory = _factoryOverride ?? platformDatabaseFactory;
    final path =
        _pathOverride ??
        (kIsWeb
            ? databaseName
            : p.join(await factory.getDatabasesPath(), databaseName));

    try {
      final db = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: databaseVersion,
          onConfigure: _onConfigure,
          onCreate: _onCreate,
          onUpgrade: _onUpgrade,
        ),
      );

      _database = db;
      return db;
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _onCreate(Database db, int version) async {
    await _createTables(db);
    await _createIndexes(db);
    await _seedDefaults(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    for (var version = oldVersion + 1; version <= newVersion; version++) {
      await _migrate(db, version);
    }
  }

  Future<void> _migrate(Database db, int version) async {
    switch (version) {
      case 1:
        break;
      case 2:
        await db.execute('''
          ALTER TABLE daily_checklist_entries
          ADD COLUMN is_demo INTEGER NOT NULL DEFAULT 0
        ''');
        break;
      case 3:
        await _migrateToV3(db);
        break;
      default:
        break;
    }
  }

  Future<void> _createTables(Database db) async {
    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        name_normalized TEXT NOT NULL,
        position INTEGER NOT NULL DEFAULT 0,
        user_id TEXT NOT NULL DEFAULT 'local',
        cloud_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (user_id, name_normalized)
      )
    ''');

    await db.execute('''
      CREATE TABLE templates (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        user_id TEXT NOT NULL DEFAULT 'local',
        cloud_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (user_id, name)
      )
    ''');

    await db.execute('''
      CREATE TABLE template_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        template_id INTEGER NOT NULL,
        category TEXT NOT NULL,
        name TEXT NOT NULL,
        position INTEGER NOT NULL DEFAULT 0,
        user_id TEXT NOT NULL DEFAULT 'local',
        cloud_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (template_id) REFERENCES templates (id)
          ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE checklists (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        weekday INTEGER NOT NULL,
        user_id TEXT NOT NULL DEFAULT 'local',
        cloud_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (user_id, weekday),
        CHECK (weekday BETWEEN 1 AND 6)
      )
    ''');

    await db.execute('''
      CREATE TABLE checklist_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        checklist_id INTEGER NOT NULL,
        category TEXT NOT NULL,
        name TEXT NOT NULL,
        position INTEGER NOT NULL DEFAULT 0,
        user_id TEXT NOT NULL DEFAULT 'local',
        cloud_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (checklist_id) REFERENCES checklists (id)
          ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE daily_checklist_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        checklist_date TEXT NOT NULL,
        source_item_id INTEGER,
        category TEXT NOT NULL,
        name TEXT NOT NULL,
        position INTEGER NOT NULL DEFAULT 0,
        is_completed INTEGER NOT NULL DEFAULT 0,
        completed_at TEXT,
        user_id TEXT NOT NULL DEFAULT 'local',
        cloud_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        is_demo INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (source_item_id) REFERENCES checklist_items (id)
          ON DELETE SET NULL
      )
    ''');
  }

  Future<void> _createIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX idx_categories_user_position
      ON categories (user_id, position, id)
    ''');

    await db.execute('''
      CREATE INDEX idx_template_items_template
      ON template_items (template_id, category, position)
    ''');

    await db.execute('''
      CREATE INDEX idx_checklist_items_checklist
      ON checklist_items (checklist_id, category, position)
    ''');

    await db.execute('''
      CREATE INDEX idx_daily_entries_date
      ON daily_checklist_entries (user_id, checklist_date)
    ''');

    await db.execute('''
      CREATE INDEX idx_daily_entries_completed
      ON daily_checklist_entries (user_id, checklist_date, is_completed)
    ''');

    await db.execute('''
      CREATE UNIQUE INDEX idx_daily_entries_date_source
      ON daily_checklist_entries (user_id, checklist_date, source_item_id)
      WHERE source_item_id IS NOT NULL
    ''');
  }

  Future<void> _seedDefaults(Database db) async {
    final now = DateTime.now().toUtc().toIso8601String();
    const userId = localUserId;

    for (var i = 0; i < AppCategories.defaultNames.length; i++) {
      final name = AppCategories.defaultNames[i];
      await db.insert('categories', {
        'name': name,
        'name_normalized': _normalizeCategoryKey(name),
        'position': i,
        'user_id': userId,
        'cloud_id': null,
        'created_at': now,
        'updated_at': now,
      });
    }

    const templates = <String, Map<String, List<String>>>{
      'Class Day Essentials': {
        'Books': ['Fundamentals of Nursing', 'Anatomy and Physiology'],
        'Papers': ['Nursing notes', 'Case study'],
        'Equipment': ['Stethoscope', 'Blood pressure cuff', 'Penlight'],
      },
      'Laboratory Day': {
        'Books': ['Laboratory manual', 'Related textbook'],
        'Papers': ['Laboratory worksheet', 'Lab notes'],
        'Equipment': ['Lab gown', 'Gloves', 'Stethoscope', 'Pen'],
      },
      'Duty Day Essentials': {
        'Books': ['Nursing reference book'],
        'Papers': ['Patient care plan', 'Duty notes', 'Clinical forms'],
        'Equipment': [
          'Stethoscope',
          'Watch with second hand',
          'Penlight',
          'Medical scissors',
          'Ballpen',
        ],
      },
    };

    for (final entry in templates.entries) {
      final templateId = await db.insert('templates', {
        'name': entry.key,
        'user_id': userId,
        'cloud_id': null,
        'created_at': now,
        'updated_at': now,
      });

      for (final category in AppCategories.defaultNames) {
        final items = entry.value[category] ?? const <String>[];
        for (var position = 0; position < items.length; position++) {
          await db.insert('template_items', {
            'template_id': templateId,
            'category': category,
            'name': items[position],
            'position': position,
            'user_id': userId,
            'cloud_id': null,
            'created_at': now,
            'updated_at': now,
          });
        }
      }
    }

    const weekdayNames = <int, String>{
      1: 'Monday',
      2: 'Tuesday',
      3: 'Wednesday',
      4: 'Thursday',
      5: 'Friday',
      6: 'Saturday',
    };

    final checklistIds = <int, int>{};
    for (final entry in weekdayNames.entries) {
      checklistIds[entry.key] = await db.insert('checklists', {
        'name': entry.value,
        'weekday': entry.key,
        'user_id': userId,
        'cloud_id': null,
        'created_at': now,
        'updated_at': now,
      });
    }

    const weekdayItems = <int, Map<String, List<String>>>{
      1: {
        'Books': ['Fundamentals of Nursing', 'Anatomy and Physiology'],
        'Papers': ['Nursing notes', 'Case study'],
        'Equipment': ['Stethoscope', 'Blood pressure cuff', 'Penlight'],
      },
      2: {
        'Books': ['Pharmacology textbook', 'Nursing Fundamentals'],
        'Papers': ['Lecture handouts'],
        'Equipment': ['Stethoscope', 'Medical scissors'],
      },
    };

    for (final dayEntry in weekdayItems.entries) {
      final checklistId = checklistIds[dayEntry.key]!;

      for (final category in AppCategories.defaultNames) {
        final items = dayEntry.value[category] ?? const <String>[];
        for (var position = 0; position < items.length; position++) {
          await db.insert('checklist_items', {
            'checklist_id': checklistId,
            'category': category,
            'name': items[position],
            'position': position,
            'user_id': userId,
            'cloud_id': null,
            'created_at': now,
            'updated_at': now,
          });
        }
      }
    }
  }

  Future<void> _migrateToV3(Database db) async {
    final now = DateTime.now().toUtc().toIso8601String();
    const userId = localUserId;

    await db.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        name_normalized TEXT NOT NULL,
        position INTEGER NOT NULL DEFAULT 0,
        user_id TEXT NOT NULL DEFAULT 'local',
        cloud_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (user_id, name_normalized)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_categories_user_position
      ON categories (user_id, position, id)
    ''');

    // Collect distinct live category strings from checklist/template items.
    final rawNames = <String>[];
    final checklistRows = await db.rawQuery(
      'SELECT DISTINCT category FROM checklist_items WHERE user_id = ?',
      [userId],
    );
    for (final row in checklistRows) {
      final value = row['category'];
      if (value is String && value.trim().isNotEmpty) rawNames.add(value);
    }
    final templateRows = await db.rawQuery(
      'SELECT DISTINCT category FROM template_items WHERE user_id = ?',
      [userId],
    );
    for (final row in templateRows) {
      final value = row['category'];
      if (value is String && value.trim().isNotEmpty) rawNames.add(value);
    }

    // Dedupe by normalized key, preferring default display names.
    final canonicalByKey = <String, String>{};
    for (final name in rawNames) {
      final normalized = _normalizeCategoryName(name);
      final key = _normalizeCategoryKey(normalized);
      if (key.isEmpty) continue;
      canonicalByKey.putIfAbsent(key, () => normalized);
    }
    for (final defaultName in AppCategories.defaultNames) {
      final key = _normalizeCategoryKey(defaultName);
      if (canonicalByKey.containsKey(key)) {
        canonicalByKey[key] = defaultName;
      }
    }

    // Deterministic order: defaults first (in default order), then others alpha.
    final orderedKeys = <String>[];
    for (final defaultName in AppCategories.defaultNames) {
      final key = _normalizeCategoryKey(defaultName);
      if (canonicalByKey.containsKey(key)) orderedKeys.add(key);
    }
    final otherKeys = canonicalByKey.keys
        .where((k) => !orderedKeys.contains(k))
        .toList()
      ..sort();
    orderedKeys.addAll(otherKeys);

    for (var i = 0; i < orderedKeys.length; i++) {
      final key = orderedKeys[i];
      final name = canonicalByKey[key]!;
      await db.insert(
        'categories',
        {
          'name': name,
          'name_normalized': key,
          'position': i,
          'user_id': userId,
          'cloud_id': null,
          'created_at': now,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    // Canonicalize live item category text. Historical snapshots are preserved.
    for (final entry in canonicalByKey.entries) {
      await _canonicalizeLiveCategory(db, userId, entry.key, entry.value, now);
    }
  }

  Future<void> _canonicalizeLiveCategory(
    Database db,
    String userId,
    String normalizedKey,
    String canonicalName,
    String now,
  ) async {
    final checklistRows = await db.query(
      'checklist_items',
      columns: ['id', 'category'],
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    for (final row in checklistRows) {
      final category = row['category'] as String? ?? '';
      if (category == canonicalName) continue;
      if (_normalizeCategoryKey(category) == normalizedKey) {
        await db.update(
          'checklist_items',
          {'category': canonicalName, 'updated_at': now},
          where: 'id = ? AND user_id = ?',
          whereArgs: [row['id'], userId],
        );
      }
    }

    final templateRows = await db.query(
      'template_items',
      columns: ['id', 'category'],
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    for (final row in templateRows) {
      final category = row['category'] as String? ?? '';
      if (category == canonicalName) continue;
      if (_normalizeCategoryKey(category) == normalizedKey) {
        await db.update(
          'template_items',
          {'category': canonicalName, 'updated_at': now},
          where: 'id = ? AND user_id = ?',
          whereArgs: [row['id'], userId],
        );
      }
    }
  }

  static String _normalizeCategoryName(String name) {
    return name.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String _normalizeCategoryKey(String name) {
    return _normalizeCategoryName(name).toLowerCase();
  }
}
