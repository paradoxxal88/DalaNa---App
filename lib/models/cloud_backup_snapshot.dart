class CloudBackupExportException implements Exception {
  CloudBackupExportException(this.message, {this.details = const <String>[]});

  final String message;
  final List<String> details;

  @override
  String toString() {
    if (details.isEmpty) return 'CloudBackupExportException: $message';
    return 'CloudBackupExportException: $message (${details.join('; ')})';
  }
}

class CloudBackupSnapshot {
  const CloudBackupSnapshot({
    required this.backupId,
    required this.sourceProfile,
    required this.schemaVersion,
    required this.mode,
    required this.categories,
    required this.checklists,
    required this.checklistItems,
    required this.templates,
    required this.templateItems,
    required this.dailyEntries,
  });

  static const String expectedBackupId = 'guest_local_copy_v1';
  static const String expectedSourceProfile = 'local';
  static const int expectedSchemaVersion = 3;
  static const String expectedMode = 'copy';

  final String backupId;
  final String sourceProfile;
  final int schemaVersion;
  final String mode;
  final List<CategoryExportRecord> categories;
  final List<ChecklistExportRecord> checklists;
  final List<ChecklistItemExportRecord> checklistItems;
  final List<TemplateExportRecord> templates;
  final List<TemplateItemExportRecord> templateItems;
  final List<DailyEntryExportRecord> dailyEntries;

  Map<String, int> get recordCountsByCollection => <String, int>{
    'categories': categories.length,
    'checklists': checklists.length,
    'checklistItems': checklistItems.length,
    'templates': templates.length,
    'templateItems': templateItems.length,
    'dailyEntries': dailyEntries.length,
  };

  int get totalSelectedRecordCount =>
      categories.length +
      checklists.length +
      checklistItems.length +
      templates.length +
      templateItems.length +
      dailyEntries.length;
}

class CategoryExportRecord {
  const CategoryExportRecord({
    required this.firestoreDocId,
    required this.sourceLocalId,
    required this.name,
    required this.nameNormalized,
    required this.position,
    required this.createdAtLocal,
    required this.updatedAtLocal,
  });

  final String firestoreDocId;
  final int sourceLocalId;
  final String name;
  final String nameNormalized;
  final int position;
  final String createdAtLocal;
  final String updatedAtLocal;

  Map<String, Object?> toFirestoreMap({
    required String backupId,
    required String sourceProfile,
    required int schemaVersion,
  }) {
    return <String, Object?>{
      'sourceLocalId': sourceLocalId,
      'name': name,
      'nameNormalized': nameNormalized,
      'position': position,
      'createdAtLocal': createdAtLocal,
      'updatedAtLocal': updatedAtLocal,
      'sourceProfile': sourceProfile,
      'schemaVersion': schemaVersion,
      'backupId': backupId,
      // ownerUid/backedUpAt are supplied/set by the future backup workflow.
    };
  }
}

class ChecklistExportRecord {
  const ChecklistExportRecord({
    required this.firestoreDocId,
    required this.sourceLocalId,
    required this.name,
    required this.weekday,
    required this.createdAtLocal,
    required this.updatedAtLocal,
  });

  final String firestoreDocId;
  final int sourceLocalId;
  final String name;
  final int weekday;
  final String createdAtLocal;
  final String updatedAtLocal;

  Map<String, Object?> toFirestoreMap({
    required String backupId,
    required String sourceProfile,
    required int schemaVersion,
  }) {
    return <String, Object?>{
      'sourceLocalId': sourceLocalId,
      'name': name,
      'weekday': weekday,
      'createdAtLocal': createdAtLocal,
      'updatedAtLocal': updatedAtLocal,
      'sourceProfile': sourceProfile,
      'schemaVersion': schemaVersion,
      'backupId': backupId,
    };
  }
}

class ChecklistItemExportRecord {
  const ChecklistItemExportRecord({
    required this.firestoreDocId,
    required this.parentChecklistFirestoreDocId,
    required this.sourceLocalId,
    required this.sourceChecklistLocalId,
    required this.checklistWeekday,
    required this.category,
    required this.name,
    required this.position,
    required this.createdAtLocal,
    required this.updatedAtLocal,
  });

  final String firestoreDocId;
  final String parentChecklistFirestoreDocId;
  final int sourceLocalId;
  final int sourceChecklistLocalId;
  final int checklistWeekday;
  final String category;
  final String name;
  final int position;
  final String createdAtLocal;
  final String updatedAtLocal;

  Map<String, Object?> toFirestoreMap({
    required String backupId,
    required String sourceProfile,
    required int schemaVersion,
  }) {
    return <String, Object?>{
      'sourceLocalId': sourceLocalId,
      'sourceChecklistLocalId': sourceChecklistLocalId,
      'checklistWeekday': checklistWeekday,
      'category': category,
      'name': name,
      'position': position,
      'createdAtLocal': createdAtLocal,
      'updatedAtLocal': updatedAtLocal,
      'sourceProfile': sourceProfile,
      'schemaVersion': schemaVersion,
      'backupId': backupId,
    };
  }
}

class TemplateExportRecord {
  const TemplateExportRecord({
    required this.firestoreDocId,
    required this.sourceLocalId,
    required this.name,
    required this.createdAtLocal,
    required this.updatedAtLocal,
  });

  final String firestoreDocId;
  final int sourceLocalId;
  final String name;
  final String createdAtLocal;
  final String updatedAtLocal;

  Map<String, Object?> toFirestoreMap({
    required String backupId,
    required String sourceProfile,
    required int schemaVersion,
  }) {
    return <String, Object?>{
      'sourceLocalId': sourceLocalId,
      'name': name,
      'createdAtLocal': createdAtLocal,
      'updatedAtLocal': updatedAtLocal,
      'sourceProfile': sourceProfile,
      'schemaVersion': schemaVersion,
      'backupId': backupId,
    };
  }
}

class TemplateItemExportRecord {
  const TemplateItemExportRecord({
    required this.firestoreDocId,
    required this.parentTemplateFirestoreDocId,
    required this.sourceLocalId,
    required this.sourceTemplateLocalId,
    required this.category,
    required this.name,
    required this.position,
    required this.createdAtLocal,
    required this.updatedAtLocal,
  });

  final String firestoreDocId;
  final String parentTemplateFirestoreDocId;
  final int sourceLocalId;
  final int sourceTemplateLocalId;
  final String category;
  final String name;
  final int position;
  final String createdAtLocal;
  final String updatedAtLocal;

  Map<String, Object?> toFirestoreMap({
    required String backupId,
    required String sourceProfile,
    required int schemaVersion,
  }) {
    return <String, Object?>{
      'sourceLocalId': sourceLocalId,
      'sourceTemplateLocalId': sourceTemplateLocalId,
      'category': category,
      'name': name,
      'position': position,
      'createdAtLocal': createdAtLocal,
      'updatedAtLocal': updatedAtLocal,
      'sourceProfile': sourceProfile,
      'schemaVersion': schemaVersion,
      'backupId': backupId,
    };
  }
}

class DailyEntryExportRecord {
  const DailyEntryExportRecord({
    required this.firestoreDocId,
    required this.sourceLocalId,
    required this.checklistDate,
    required this.sourceItemLocalId,
    required this.category,
    required this.name,
    required this.position,
    required this.isCompleted,
    required this.completedAtLocal,
    required this.isDemo,
    required this.createdAtLocal,
    required this.updatedAtLocal,
  });

  final String firestoreDocId;
  final int sourceLocalId;
  final String checklistDate; // YYYY-MM-DD
  final int? sourceItemLocalId;
  final String category;
  final String name;
  final int position;
  final bool isCompleted;
  final String? completedAtLocal;
  final bool isDemo;
  final String createdAtLocal;
  final String updatedAtLocal;

  Map<String, Object?> toFirestoreMap({
    required String backupId,
    required String sourceProfile,
    required int schemaVersion,
  }) {
    return <String, Object?>{
      'sourceLocalId': sourceLocalId,
      'checklistDate': checklistDate,
      'sourceItemLocalId': sourceItemLocalId,
      'category': category,
      'name': name,
      'position': position,
      'isCompleted': isCompleted,
      'completedAtLocal': completedAtLocal,
      'isDemo': isDemo,
      'createdAtLocal': createdAtLocal,
      'updatedAtLocal': updatedAtLocal,
      'sourceProfile': sourceProfile,
      'schemaVersion': schemaVersion,
      'backupId': backupId,
    };
  }
}
