import 'model_utils.dart';

class DailyChecklistEntry {
  const DailyChecklistEntry({
    required this.id,
    required this.checklistDate,
    required this.sourceItemId,
    required this.category,
    required this.name,
    required this.position,
    required this.isCompleted,
    required this.completedAt,
    required this.userId,
    this.cloudId,
    required this.createdAt,
    required this.updatedAt,
    this.isDemo = false,
  });

  final int id;
  final DateTime checklistDate;
  final int? sourceItemId;
  final String category;
  final String name;
  final int position;
  final bool isCompleted;
  final DateTime? completedAt;
  final String userId;
  final String? cloudId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDemo;

  factory DailyChecklistEntry.fromMap(Map<String, Object?> map) {
    return DailyChecklistEntry(
      id: intValue(map['id']),
      checklistDate: parseDateOnly(map['checklist_date']),
      sourceItemId: nullableIntValue(map['source_item_id']),
      category: map['category'] as String,
      name: map['name'] as String,
      position: intValue(map['position']),
      isCompleted: boolValue(map['is_completed']),
      completedAt: map['completed_at'] == null
          ? null
          : parseTimestamp(map['completed_at']),
      userId: map['user_id'] as String,
      cloudId: map['cloud_id'] as String?,
      createdAt: parseTimestamp(map['created_at']),
      updatedAt: parseTimestamp(map['updated_at']),
      isDemo: boolValue(map['is_demo'] ?? 0),
    );
  }

  Map<String, Object?> toMap({bool includeId = true}) {
    return {
      if (includeId) 'id': id,
      'checklist_date': dateOnlyString(checklistDate),
      'source_item_id': sourceItemId,
      'category': category,
      'name': name,
      'position': position,
      'is_completed': boolToInt(isCompleted),
      'completed_at': completedAt == null
          ? null
          : timestampString(completedAt!),
      'user_id': userId,
      'cloud_id': cloudId,
      'created_at': timestampString(createdAt),
      'updated_at': timestampString(updatedAt),
      'is_demo': boolToInt(isDemo),
    };
  }

  DailyChecklistEntry copyWith({
    int? id,
    DateTime? checklistDate,
    int? sourceItemId,
    String? category,
    String? name,
    int? position,
    bool? isCompleted,
    DateTime? completedAt,
    String? userId,
    String? cloudId,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isDemo,
  }) {
    return DailyChecklistEntry(
      id: id ?? this.id,
      checklistDate: checklistDate ?? this.checklistDate,
      sourceItemId: sourceItemId ?? this.sourceItemId,
      category: category ?? this.category,
      name: name ?? this.name,
      position: position ?? this.position,
      isCompleted: isCompleted ?? this.isCompleted,
      completedAt: completedAt ?? this.completedAt,
      userId: userId ?? this.userId,
      cloudId: cloudId ?? this.cloudId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDemo: isDemo ?? this.isDemo,
    );
  }
}
