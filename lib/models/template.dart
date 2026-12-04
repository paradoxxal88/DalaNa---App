import 'model_utils.dart';
import 'template_item.dart';

class Template {
  const Template({
    required this.id,
    required this.name,
    required this.items,
    required this.userId,
    this.cloudId,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String name;
  final List<TemplateItem> items;
  final String userId;
  final String? cloudId;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get itemCount => items.length;

  Map<String, List<TemplateItem>> get itemsByCategory {
    final grouped = <String, List<TemplateItem>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.category, () => []).add(item);
    }
    return grouped;
  }

  factory Template.fromMap(
    Map<String, Object?> map, {
    List<TemplateItem> items = const [],
  }) {
    return Template(
      id: intValue(map['id']),
      name: map['name'] as String,
      items: items,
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
      'user_id': userId,
      'cloud_id': cloudId,
      'created_at': timestampString(createdAt),
      'updated_at': timestampString(updatedAt),
    };
  }

  Template copyWith({
    int? id,
    String? name,
    List<TemplateItem>? items,
    String? userId,
    String? cloudId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Template(
      id: id ?? this.id,
      name: name ?? this.name,
      items: items ?? this.items,
      userId: userId ?? this.userId,
      cloudId: cloudId ?? this.cloudId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
