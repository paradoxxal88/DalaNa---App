import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/app_categories.dart';
import '../models/category.dart';
import '../models/checklist.dart';
import '../models/checklist_item.dart';
import '../models/model_utils.dart';
import '../services/category_service.dart';
import '../services/checklist_service.dart';
import '../services/reminder_service.dart';
import '../theme/app_colors.dart';
import 'lists_screen.dart';
import 'settings_screen.dart';
import 'statistics_screen.dart';
import 'template/template_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialDate, this.initialShowTomorrow = false});

  final DateTime? initialDate;
  final bool initialShowTomorrow;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late bool _showTomorrow;
  bool _loading = true;
  Object? _error;
  late final DateTime _baseDate;
  DayChecklist? _today;
  DayChecklist? _tomorrow;
  List<Category> _categories = const [];
  final ScrollController _scrollController = ScrollController();

  DateTime get _selectedDate {
    return dateOnly(_baseDate.add(Duration(days: _showTomorrow ? 1 : 0)));
  }

  DayChecklist? get _selectedDay => _showTomorrow ? _tomorrow : _today;

  List<DayChecklistItem> get _selectedItems => _selectedDay?.items ?? const [];

  List<String> get _categoryNames => _categories.map((c) => c.name).toList();

  Map<String, List<DayChecklistItem>> get _groupedItems {
    final grouped = <String, List<DayChecklistItem>>{
      for (final category in _categoryNames) category: <DayChecklistItem>[],
    };

    for (final item in _selectedItems) {
      grouped.putIfAbsent(item.item.category, () => []).add(item);
    }

    return grouped;
  }

  Color get _accent => AppColors.lightDarkPrimaryBlue;

  Color get _secondaryText => AppColors.lightSecondaryText;

  int _itemCount(bool tomorrow) {
    final day = tomorrow ? _tomorrow : _today;
    return day?.items.length ?? 0;
  }

  int _completedCount(bool tomorrow) {
    final day = tomorrow ? _tomorrow : _today;
    return day?.completedCount ?? 0;
  }

  int get _totalItems => _selectedItems.length;

  int get _completedItems {
    return _selectedItems.where((item) => item.isCompleted).length;
  }

  int get _remaining => _totalItems - _completedItems;

  String _greeting() {
    final hour = DateTime.now().hour;

    if (hour < 12) return 'Good morning, Student!';
    if (hour < 17) return 'Good afternoon, Student!';
    return 'Good evening, Student!';
  }

  String _formattedDate(DateTime date) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return '${weekdays[date.weekday - 1]}, '
        '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  @override
  void initState() {
    super.initState();
    _showTomorrow = widget.initialShowTomorrow;
    _baseDate = widget.initialDate ?? DateTime.now();
    _loadData();
  }

  Future<void> _loadData() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final todayDate = dateOnly(_baseDate);
      final tomorrowDate = todayDate.add(const Duration(days: 1));

      final categories = await CategoryService.instance.getCategories();
      final today = await ChecklistService.instance.getDayChecklist(todayDate);
      final tomorrow = await ChecklistService.instance.getDayChecklist(
        tomorrowDate,
      );

      if (!mounted) return;

      setState(() {
        _categories = categories;
        _today = today;
        _tomorrow = tomorrow;
        _loading = false;
        _error = null;
      });
      try {
        await ReminderService.instance.reconcile();
      } catch (error) {
        debugPrint('Reminder reconcile failed: $error');
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _toggleItem(DayChecklistItem dayItem, bool? value) async {
    final newValue = value ?? false;
    if (dayItem.isCompleted == newValue) return;

    final previousValue = dayItem.isCompleted;
    final date = _selectedDate;

    _setItemCompleted(dayItem.item.id, newValue);

    if (newValue) {
      HapticFeedback.lightImpact();
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            newValue
                ? 'Packed: ${dayItem.item.name}'
                : 'Unpacked: ${dayItem.item.name}',
          ),
          persist: false,
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (!mounted) return;
              _setItemCompleted(dayItem.item.id, previousValue);
              _persistCompletion(
                date: date,
                item: dayItem.item,
                isCompleted: previousValue,
              );
            },
          ),
        ),
      );

    await _persistCompletion(
      date: date,
      item: dayItem.item,
      isCompleted: newValue,
    );
  }

  void _setItemCompleted(int itemId, bool isCompleted) {
    setState(() {
      DayChecklist? updateDay(DayChecklist? day) {
        if (day == null) return null;
        return DayChecklist(
          date: day.date,
          checklist: day.checklist,
          items: day.items
              .map(
                (item) => item.item.id == itemId
                    ? item.copyWith(isCompleted: isCompleted)
                    : item,
              )
              .toList(),
        );
      }

      if (_showTomorrow) {
        _tomorrow = updateDay(_tomorrow);
      } else {
        _today = updateDay(_today);
      }
    });
  }

  Future<void> _persistCompletion({
    required DateTime date,
    required ChecklistItem item,
    required bool isCompleted,
  }) async {
    try {
      await ChecklistService.instance.setItemCompleted(
        date: date,
        item: item,
        isCompleted: isCompleted,
      );
      try {
        await ReminderService.instance.onChecklistCompletedChange(date);
      } catch (error) {
        debugPrint('Reminder update failed: $error');
      }
    } catch (error) {
      if (!mounted) return;

      _setItemCompleted(item.id, !isCompleted);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save item: $error')));
    }
  }

  Future<void> _addItem() async {
    final date = _selectedDate;
    if (date.weekday > DateTime.saturday) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No checklist is scheduled on Sunday.')),
      );
      return;
    }

    final categories = _categoryNames;
    if (categories.isEmpty) return;

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _HomeAddItemDialog(categories: categories),
    );

    if (result == null || !mounted) return;

    final day = _selectedDay;
    final checklist = day?.checklist;
    if (checklist == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This checklist is not available.')),
      );
      return;
    }

    try {
      await ChecklistService.instance.addItem(
        checklistId: checklist.id,
        category: result['category']!,
        name: result['name']!,
      );
      await _loadData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not add item: $error')));
    }
  }

  Future<void> _openLists() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ListsScreen()),
    );
    if (mounted) {
      await _loadData();
    }
  }

  Future<void> _openTemplates() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const TemplatesScreen()),
    );
    if (mounted) {
      await _loadData();
    }
  }

  Future<void> _openStatistics() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const StatisticsScreen()),
    );
    if (mounted) {
      await _loadData();
    }
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = _secondaryText;

    final date = _selectedDate;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text(
          'DalaNa',
          style: TextStyle(fontFamily: 'GochiHand', fontSize: 27),
        ),
        actions: [
          IconButton(
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _greeting(),
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 18),

              _buildDaySelector(theme, secondary),

              const SizedBox(height: 12),

              Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 15,
                    color: secondary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formattedDate(date),
                    style: TextStyle(fontSize: 14, color: secondary),
                  ),
                ],
              ),

              const SizedBox(height: 20),

              _buildProgressCard(theme, secondary),

              const SizedBox(height: 24),

              Text(
                'Checklist',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 5),

              Text(
                'Check your essentials before heading out.',
                style: TextStyle(fontSize: 14, color: secondary),
              ),
              const SizedBox(height: 16),

              if (_loading)
                _buildLoadingState(theme, secondary)
              else if (_error != null)
                _buildErrorState(theme, secondary)
              else if (_selectedItems.isEmpty)
                _buildEmptyState(theme, secondary)
              else
                ..._categoryNames
                    .where(
                      (category) =>
                          (_groupedItems[category]?.isNotEmpty ?? false),
                    )
                    .map(
                      (category) => _buildCategoryCard(
                        theme,
                        category,
                        _groupedItems[category] ?? const [],
                      ),
                    ),

              const SizedBox(height: 4),

              OutlinedButton.icon(
                onPressed: _addItem,
                icon: const Icon(Icons.add),
                label: const Text('Add item'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 52),
                  foregroundColor: _accent,
                  side: BorderSide(color: theme.colorScheme.outline),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        onDestinationSelected: (index) {
          if (index == 0) {
            if (MediaQuery.disableAnimationsOf(context)) {
              _scrollController.jumpTo(0);
            } else {
              _scrollController.animateTo(
                0,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOut,
              );
            }
          } else if (index == 1) {
            _openLists();
          } else if (index == 2) {
            _openTemplates();
          } else {
            _openStatistics();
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
            label: 'Templates',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            label: 'Statistics',
          ),
        ],
      ),
    );
  }

  Widget _buildDaySelector(ThemeData theme, Color secondary) {
    final accent = _accent;

    return SegmentedButton<String>(
      showSelectedIcon: false,
      expandedInsets: EdgeInsets.zero,
      segments: [
        ButtonSegment(
          value: 'today',
          label: Text('Today · ${_remainingFor(false)} left'),
        ),
        ButtonSegment(
          value: 'tomorrow',
          label: Text('Tomorrow · ${_remainingFor(true)} left'),
        ),
      ],
      selected: {_showTomorrow ? 'tomorrow' : 'today'},
      onSelectionChanged: (selection) {
        setState(() {
          _showTomorrow = selection.contains('tomorrow');
        });
      },
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 54)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? theme.colorScheme.onPrimary
              : secondary;
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? accent
              : theme.colorScheme.surface;
        }),
        side: WidgetStatePropertyAll(
          BorderSide(color: theme.colorScheme.outline.withValues(alpha: 0.6)),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  int _remainingFor(bool tomorrow) {
    return _itemCount(tomorrow) - _completedCount(tomorrow);
  }

  Widget _buildProgressCard(ThemeData theme, Color secondary) {
    final fraction = _totalItems == 0 ? 0.0 : _completedItems / _totalItems;

    final accent = _accent;
    final track = theme.colorScheme.outline.withValues(alpha: 0.3);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final halfWidth = (constraints.maxWidth - 1) / 2;
            final size = 138.0.clamp(110.0, halfWidth - 8);

            return Row(
              children: [
                SizedBox(
                  width: halfWidth,
                  child: Center(
                    child: SizedBox(
                      width: size,
                      height: size,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: fraction),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 700),
                        curve: Curves.easeInOutCubic,
                        builder: (context, value, _) {
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox.expand(
                                child: CircularProgressIndicator(
                                  value: value,
                                  strokeWidth: 12,
                                  strokeCap: StrokeCap.round,
                                  backgroundColor: track,
                                  valueColor: AlwaysStoppedAnimation(accent),
                                ),
                              ),
                              Text(
                                '${(value * 100).round()}%',
                                style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 1,
                  height: 120,
                  color: theme.colorScheme.outline.withValues(alpha: 0.5),
                ),
                SizedBox(
                  width: halfWidth,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16, right: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Packing progress',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: secondary,
                          ),
                        ),
                        const SizedBox(height: 9),
                        Text(
                          '$_completedItems of $_totalItems packed',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          _totalItems == 0
                              ? 'Add an item to begin.'
                              : _remaining == 0
                              ? 'All packed — you’re ready!'
                              : '$_remaining items left to pack',
                          style: TextStyle(fontSize: 13, color: secondary),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCategoryCard(
    ThemeData theme,
    String category,
    List<DayChecklistItem> items,
  ) {
    final secondary = _secondaryText;

    final completed = items.where((item) => item.isCompleted).length;

    final fraction = items.isEmpty ? 0.0 : completed / items.length;

    final icon = AppCategories.iconFor(category);

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: _accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    category,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  '$completed/${items.length}',
                  style: TextStyle(fontSize: 13, color: secondary),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 6,
                backgroundColor: theme.colorScheme.primaryContainer.withValues(
                  alpha: 0.6,
                ),
                valueColor: AlwaysStoppedAnimation(_accent),
              ),
            ),
            const SizedBox(height: 8),
            for (final item in items)
              CheckboxListTile(
                value: item.isCompleted,
                onChanged: (value) => _toggleItem(item, value),
                contentPadding: const EdgeInsets.symmetric(horizontal: 0),
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                checkColor: theme.colorScheme.onPrimary,
                fillColor: WidgetStateProperty.resolveWith((states) {
                  return states.contains(WidgetState.selected)
                      ? _accent
                      : null;
                }),
                title: Text(
                  item.item.name,
                  style: TextStyle(
                    fontSize: 14,
                    color: item.isCompleted
                        ? secondary
                        : theme.colorScheme.onSurface,
                    decoration: item.isCompleted
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                    decorationColor: secondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState(ThemeData theme, Color secondary) {
    return const SizedBox(
      width: double.infinity,
      child: Card(
        margin: EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Center(
            child: SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(ThemeData theme, Color secondary) {
    return SizedBox(
      width: double.infinity,
      child: Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.error_outline, size: 40, color: theme.colorScheme.error),
              const SizedBox(height: 12),
              Text(
                'Could not load your checklist.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Check your local database and try again.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: secondary),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loadData,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, Color secondary) {
    final isSunday = _selectedDate.weekday == DateTime.sunday;

    return SizedBox(
      width: double.infinity,
      child: Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            children: [
              Icon(
                Icons.inbox_outlined,
                size: 42,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                isSunday
                    ? 'No checklist on Sunday'
                    : 'Nothing to pack ${_showTomorrow ? 'tomorrow' : 'today'}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isSunday
                    ? 'Checklists are available Monday to Saturday.'
                    : 'Tap “Add item” to start a checklist.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: secondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeAddItemDialog extends StatefulWidget {
  const _HomeAddItemDialog({required this.categories});

  final List<String> categories;

  @override
  State<_HomeAddItemDialog> createState() => _HomeAddItemDialogState();
}

class _HomeAddItemDialogState extends State<_HomeAddItemDialog> {
  final TextEditingController _nameController = TextEditingController();

  late String _category;
  String? _error;

  @override
  void initState() {
    super.initState();
    _category = widget.categories.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();

    if (name.isEmpty) {
      setState(() {
        _error = 'Enter an item name.';
      });
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, {'name': name, 'category': _category});
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add an item'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Item name',
              hintText: 'e.g. Stethoscope',
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) {
                setState(() {
                  _error = null;
                });
              }
            },
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Category'),
            items: widget.categories
                .map(
                  (category) =>
                      DropdownMenuItem(value: category, child: Text(category)),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _category = value;
                });
              }
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}
