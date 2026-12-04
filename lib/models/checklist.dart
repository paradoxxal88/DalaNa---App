import 'checklist_item.dart';
import 'model_utils.dart';

class Checklist {
  const Checklist({
    required this.id,
    required this.name,
    required this.weekday,
    required this.userId,
    this.cloudId,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String name;
  final int weekday;
  final String userId;
  final String? cloudId;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory Checklist.fromMap(Map<String, Object?> map) {
    return Checklist(
      id: intValue(map['id']),
      name: map['name'] as String,
      weekday: intValue(map['weekday']),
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
      'weekday': weekday,
      'user_id': userId,
      'cloud_id': cloudId,
      'created_at': timestampString(createdAt),
      'updated_at': timestampString(updatedAt),
    };
  }

  Checklist copyWith({
    int? id,
    String? name,
    int? weekday,
    String? userId,
    String? cloudId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Checklist(
      id: id ?? this.id,
      name: name ?? this.name,
      weekday: weekday ?? this.weekday,
      userId: userId ?? this.userId,
      cloudId: cloudId ?? this.cloudId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class ChecklistWithItems {
  const ChecklistWithItems({required this.checklist, required this.items});

  final Checklist checklist;
  final List<ChecklistItem> items;
}

class DayChecklist {
  const DayChecklist({
    required this.date,
    required this.checklist,
    required this.items,
  });

  final DateTime date;
  final Checklist? checklist;
  final List<DayChecklistItem> items;

  int get completedCount {
    return items.where((item) => item.isCompleted).length;
  }

  int get remainingCount => items.length - completedCount;
}

class DayChecklistItem {
  const DayChecklistItem({required this.item, required this.isCompleted});

  final ChecklistItem item;
  final bool isCompleted;

  DayChecklistItem copyWith({bool? isCompleted}) {
    return DayChecklistItem(
      item: item,
      isCompleted: isCompleted ?? this.isCompleted,
    );
  }
}
