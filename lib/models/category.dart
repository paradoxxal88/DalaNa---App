import 'model_utils.dart';

class Category {
  const Category({
    required this.id,
    required this.name,
    required this.nameNormalized,
    required this.position,
    required this.userId,
    this.cloudId,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String name;
  final String nameNormalized;
  final int position;
  final String userId;
  final String? cloudId;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory Category.fromMap(Map<String, Object?> map) {
    return Category(
      id: intValue(map['id']),
      name: map['name'] as String,
      nameNormalized: map['name_normalized'] as String,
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
      'name': name,
      'name_normalized': nameNormalized,
      'position': position,
      'user_id': userId,
      'cloud_id': cloudId,
      'created_at': timestampString(createdAt),
      'updated_at': timestampString(updatedAt),
    };
  }

  Category copyWith({
    int? id,
    String? name,
    String? nameNormalized,
    int? position,
    String? userId,
    String? cloudId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Category(
      id: id ?? this.id,
      name: name ?? this.name,
      nameNormalized: nameNormalized ?? this.nameNormalized,
      position: position ?? this.position,
      userId: userId ?? this.userId,
      cloudId: cloudId ?? this.cloudId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
