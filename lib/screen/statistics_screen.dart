import 'package:flutter/material.dart';

import '../models/statistics_summary.dart';
import '../services/statistics_service.dart';
import '../theme/app_colors.dart';
import 'lists_screen.dart';
import 'template/template_screen.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  bool _loading = true;
  Object? _error;
  StatisticsSummary? _summary;

  Color _accent(ThemeData theme) {
    return theme.brightness == Brightness.light
        ? AppColors.lightDarkPrimaryBlue
        : AppColors.darkPrimaryBlue;
  }

  Color _secondaryText(ThemeData theme) {
    return theme.brightness == Brightness.light
        ? AppColors.lightSecondaryText
        : AppColors.darkSecondaryText;
  }

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final summary = await StatisticsService.instance.getSummary();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _openPreviousScreen() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  void _showComingSoon() {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Settings are coming soon!')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = _secondaryText(theme);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text(
          'DalaNa',
          style: TextStyle(fontFamily: 'GochiHand', fontSize: 27),
        ),
        actions: [
          IconButton(
            onPressed: _loadSummary,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh statistics',
          ),
          IconButton(
            onPressed: _showComingSoon,
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Text(
              'Statistics',
              style: TextStyle(
                fontFamily: 'GochiHand',
                fontSize: 34,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Track how consistently you pack your school essentials.',
              style: TextStyle(fontSize: 14, color: secondary),
            ),
            const SizedBox(height: 22),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _buildErrorCard(theme, secondary)
            else if (_summary != null)
              ..._buildSummary(theme, secondary, _summary!),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 3,
        onDestinationSelected: (index) {
          if (index == 0) {
            _openPreviousScreen();
          } else if (index == 1) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const ListsScreen()),
            );
          } else if (index == 2) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const TemplatesScreen()),
            );
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.checklist_outlined),
            selectedIcon: Icon(Icons.checklist),
            label: 'Lists',
          ),
          NavigationDestination(
            icon: Icon(Icons.layers_outlined),
            selectedIcon: Icon(Icons.layers),
            label: 'Templates',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Statistics',
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSummary(
    ThemeData theme,
    Color secondary,
    StatisticsSummary summary,
  ) {
    return [
      _buildTodayCard(theme, secondary, summary),
      const SizedBox(height: 14),
      _buildLast30Card(theme, secondary, summary),
      const SizedBox(height: 22),
      Text(
        'Most Forgotten Items',
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Items you missed most often in the last 30 days.',
        style: TextStyle(fontSize: 13, color: secondary),
      ),
      const SizedBox(height: 12),
      if (summary.mostForgotten.isEmpty)
        _buildEmptyCard(
          theme,
          secondary,
          icon: Icons.check_circle_outline,
          message: 'No missed items in the last 30 days. Great job!',
        )
      else
        Card(
          elevation: 0,
          child: Column(
            children: [
              for (
                var index = 0;
                index < summary.mostForgotten.length;
                index++
              ) ...[
                if (index > 0)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: theme.colorScheme.outline.withValues(alpha: 0.2),
                  ),
                _buildForgottenTile(
                  theme,
                  secondary,
                  summary.mostForgotten[index],
                  index + 1,
                ),
              ],
            ],
          ),
        ),
      const SizedBox(height: 22),
      Text(
        'Last 7 Days',
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 12),
      _buildChartCard(theme, secondary, summary),
      const SizedBox(height: 22),
      Text(
        'Local Data',
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _buildCountTile(
              theme,
              secondary,
              value: '${summary.totalTemplates}',
              label: 'Templates',
              icon: Icons.layers_outlined,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildCountTile(
              theme,
              secondary,
              value: '${summary.totalChecklistItems}',
              label: 'List items',
              icon: Icons.checklist_outlined,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildCountTile(
              theme,
              secondary,
              value: '${summary.totalSnapshotEntries}',
              label: 'Snapshots',
              icon: Icons.calendar_month_outlined,
            ),
          ),
        ],
      ),
      const SizedBox(height: 18),
      Text(
        'A completed day is counted only after it appears in the daily '
        'snapshot. Sunday is not part of the weekly checklist.',
        style: TextStyle(fontSize: 12, height: 1.45, color: secondary),
      ),
    ];
  }

  Widget _buildTodayCard(
    ThemeData theme,
    Color secondary,
    StatisticsSummary summary,
  ) {
    final isSunday = DateTime.now().weekday == DateTime.sunday;

    return Card(
      elevation: 0,
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.today_outlined,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 8),
                Text(
                  'Today',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const Spacer(),
                Text(
                  isSunday
                      ? 'No checklist'
                      : '${summary.todayCompleted}/${summary.todayScheduled} packed',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: LinearProgressIndicator(
                value: summary.todayPackingRate,
                minHeight: 10,
                backgroundColor: theme.colorScheme.onPrimaryContainer
                    .withValues(alpha: 0.18),
                color: _accent(theme),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              isSunday
                  ? 'Sunday has no scheduled checklist.'
                  : summary.todayScheduled == 0
                  ? 'No items scheduled for today.'
                  : '${(summary.todayPackingRate * 100).round()}% packed '
                        '· ${summary.todayMissed} remaining',
              style: TextStyle(
                color: theme.colorScheme.onPrimaryContainer.withValues(
                  alpha: 0.85,
                ),
                fontSize: 13,
              ),
            ),
            if (summary.todayCategories.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: summary.todayCategories.map((category) {
                  return Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${category.category} '
                      '${category.completed}/${category.scheduled}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLast30Card(
    ThemeData theme,
    Color secondary,
    StatisticsSummary summary,
  ) {
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Last 30 Days',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  summary.last30Scheduled == 0
                      ? 'No snapshots yet'
                      : '${summary.last30Days.length} days tracked',
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${(summary.last30PackingRate * 100).round()}%',
                  style: TextStyle(
                    fontFamily: 'GochiHand',
                    fontSize: 44,
                    height: 0.9,
                    color: _accent(theme),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    'packing rate',
                    style: TextStyle(color: secondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildMetric(
                    theme,
                    secondary,
                    value: '${summary.last30Completed}',
                    label: 'Packed',
                    color: _accent(theme),
                  ),
                ),
                Expanded(
                  child: _buildMetric(
                    theme,
                    secondary,
                    value: '${summary.last30Missed}',
                    label: 'Missed',
                    color: Colors.redAccent,
                  ),
                ),
                Expanded(
                  child: _buildMetric(
                    theme,
                    secondary,
                    value: '${summary.last30Scheduled}',
                    label: 'Scheduled',
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetric(
    ThemeData theme,
    Color secondary, {
    required String value,
    required String label,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(label, style: TextStyle(fontSize: 12, color: secondary)),
      ],
    );
  }

  Widget _buildForgottenTile(
    ThemeData theme,
    Color secondary,
    ForgottenItemStatistics item,
    int rank,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Text(
              '$rank',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  item.category,
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${item.missed}x missed',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.redAccent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartCard(
    ThemeData theme,
    Color secondary,
    StatisticsSummary summary,
  ) {
    final days = summary.last7Days;

    if (days.isEmpty) {
      return _buildEmptyCard(
        theme,
        secondary,
        icon: Icons.bar_chart_outlined,
        message: 'Daily bars will appear after your first saved snapshot.',
      );
    }

    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: days.map((day) {
            final rate = day.packingRate;
            final height = rate <= 0
                ? 4.0
                : (86 * rate).clamp(4.0, 86.0).toDouble();

            return Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${(rate * 100).round()}%',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: secondary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    height: 90,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.bottomCenter,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Container(
                      height: height,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: _accent(theme),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    weekdays[day.date.weekday - 1],
                    style: TextStyle(fontSize: 11, color: secondary),
                  ),
                  Text(
                    '${day.date.day}',
                    style: TextStyle(fontSize: 10, color: secondary),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildCountTile(
    ThemeData theme,
    Color secondary, {
    required String value,
    required String label,
    required IconData icon,
  }) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 10),
        child: Column(
          children: [
            Icon(icon, size: 22, color: _accent(theme)),
            const SizedBox(height: 7),
            Text(
              value,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, color: secondary)),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyCard(
    ThemeData theme,
    Color secondary, {
    required IconData icon,
    required String message,
  }) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(icon, size: 38, color: theme.colorScheme.outline),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: secondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorCard(ThemeData theme, Color secondary) {
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.error_outline, size: 40, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(
              'Could not load statistics.',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Check your local database and try again.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: secondary),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _loadSummary,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
