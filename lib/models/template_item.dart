import 'model_utils.dart';

class TemplateItem {
  const TemplateItem({
    required this.id,
    required this.templateId,
    required this.category,
    required this.name,
    required this.position,
    required this.userId,
    this.cloudId,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final int templateId;
  final String category;
  final String name;
  final int position;
  final String userId;
  final String? cloudId;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory TemplateItem.fromMap(Map<String, Object?> map) {
    return TemplateItem(
      id: intValue(map['id']),
      templateId: intValue(map['template_id']),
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
      'template_id': templateId,
      'category': category,
      'name': name,
      'position': position,
      'user_id': userId,
      'cloud_id': cloudId,
      'created_at': timestampString(createdAt),
      'updated_at': timestampString(updatedAt),
    };
  }

  TemplateItem copyWith({
    int? id,
    int? templateId,
    String? category,
    String? name,
    int? position,
    String? userId,
    String? cloudId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return TemplateItem(
      id: id ?? this.id,
      templateId: templateId ?? this.templateId,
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
