class DailyStatistics {
  const DailyStatistics({
    required this.date,
    required this.scheduled,
    required this.completed,
  });

  final DateTime date;
  final int scheduled;
  final int completed;

  int get missed => scheduled - completed;

  double get packingRate => scheduled == 0 ? 0 : completed / scheduled;
}

class ForgottenItemStatistics {
  const ForgottenItemStatistics({
    required this.name,
    required this.category,
    required this.scheduled,
    required this.completed,
    required this.missed,
  });

  final String name;
  final String category;
  final int scheduled;
  final int completed;
  final int missed;
}

class CategoryStatistics {
  const CategoryStatistics({
    required this.category,
    required this.scheduled,
    required this.completed,
  });

  final String category;
  final int scheduled;
  final int completed;

  int get missed => scheduled - completed;

  double get packingRate => scheduled == 0 ? 0 : completed / scheduled;
}

class StatisticsSummary {
  const StatisticsSummary({
    required this.generatedAt,
    required this.rangeStart,
    required this.rangeEnd,
    required this.totalChecklists,
    required this.totalChecklistItems,
    required this.totalTemplates,
    required this.totalSnapshotEntries,
    required this.todayScheduled,
    required this.todayCompleted,
    required this.last30Scheduled,
    required this.last30Completed,
    required this.last30Days,
    required this.mostForgotten,
    required this.todayCategories,
  });

  final DateTime generatedAt;
  final DateTime rangeStart;
  final DateTime rangeEnd;
  final int totalChecklists;
  final int totalChecklistItems;
  final int totalTemplates;
  final int totalSnapshotEntries;
  final int todayScheduled;
  final int todayCompleted;
  final int last30Scheduled;
  final int last30Completed;
  final List<DailyStatistics> last30Days;
  final List<ForgottenItemStatistics> mostForgotten;
  final List<CategoryStatistics> todayCategories;

  int get todayMissed => todayScheduled - todayCompleted;

  int get last30Missed => last30Scheduled - last30Completed;

  double get todayPackingRate {
    return todayScheduled == 0 ? 0 : todayCompleted / todayScheduled;
  }

  double get last30PackingRate {
    return last30Scheduled == 0 ? 0 : last30Completed / last30Scheduled;
  }

  List<DailyStatistics> get last7Days {
    final days = last30Days.length <= 7
        ? last30Days
        : last30Days.sublist(last30Days.length - 7);
    return days;
  }
}
