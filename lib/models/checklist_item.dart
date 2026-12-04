import 'model_utils.dart';

class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.checklistId,
    required this.category,
    required this.name,
    required this.position,
    required this.userId,
    this.cloudId,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final int checklistId;
  final String category;
  final String name;
  final int position;
  final String userId;
  final String? cloudId;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory ChecklistItem.fromMap(Map<String, Object?> map) {
    return ChecklistItem(
      id: intValue(map['id']),
      checklistId: intValue(map['checklist_id']),
      category: map['category'] as String,
      name: map['name'] as String,
      position: intValue(map['position']),
      userId: map['user_id'] as String,
      cloudId: map['cloud_id'] as String?,
      createdAt: parseTimestamp(map['created_at']),
      updatedAt: parseTimestamp(map['updated_at']),
    );
  }

  Map<String, Object?> toMap({bool includeId = true}) {
    return {
      if (includeId) 'id': id,
      'checklist_id': checklistId,
      'category': category,
      'name': name,
      'position': position,
      'user_id': userId,
      'cloud_id': cloudId,
      'created_at': timestampString(createdAt),
      'updated_at': timestampString(updatedAt),
    };
  }

  ChecklistItem copyWith({
    int? id,
    int? checklistId,
    String? category,
    String? name,
    int? position,
    String? userId,
    String? cloudId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ChecklistItem(
      id: id ?? this.id,
      checklistId: checklistId ?? this.checklistId,
      category: category ?? this.category,
      name: name ?? this.name,
      position: position ?? this.position,
      userId: userId ?? this.userId,
      cloudId: cloudId ?? this.cloudId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
