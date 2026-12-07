import 'package:flutter/material.dart';

import '../models/app_categories.dart';
import '../models/category.dart';
import '../models/checklist.dart';
import '../models/checklist_item.dart';
import '../models/template.dart';
import '../services/category_service.dart';
import '../services/checklist_service.dart';
import '../services/template_service.dart';
import '../theme/app_colors.dart';

import 'categories_screen.dart';
import 'settings_screen.dart';
import 'statistics_screen.dart';
import 'template/template_screen.dart';

class ListsScreen extends StatefulWidget {
  const ListsScreen({super.key});

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends State<ListsScreen> {
  static const List<String> _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  int _selectedDay = 0;
  bool _loading = true;
  Object? _error;
  List<ChecklistWithItems> _weeklyChecklists = const [];
  List<Category> _categories = const [];

  final Set<String> _expandedCategories = {};
  final Set<String> _seenCategories = {};

  String get _selectedWeekday => _weekdays[_selectedDay];

  ChecklistWithItems? get _selectedChecklistData {
    final weekday = _selectedDay + 1;
    for (final data in _weeklyChecklists) {
      if (data.checklist.weekday == weekday) return data;
    }
    return null;
  }

  Checklist? get _selectedChecklist => _selectedChecklistData?.checklist;

  List<ChecklistItem> get _currentItems =>
      _selectedChecklistData?.items ?? const [];

  List<String> get _categoryNames => _categories.map((c) => c.name).toList();

  Map<String, List<ChecklistItem>> get _groupedCurrentItems {
    final grouped = <String, List<ChecklistItem>>{
      for (final category in _categoryNames) category: <ChecklistItem>[],
    };
    for (final item in _currentItems) {
      grouped.putIfAbsent(item.category, () => []).add(item);
    }
    return grouped;
  }

  Color get _accent => AppColors.lightDarkPrimaryBlue;

  Color get _secondaryText => AppColors.lightSecondaryText;

  IconData _categoryIcon(String category) => AppCategories.iconFor(category);

  @override
  void initState() {
    super.initState();
    _loadLists();
  }

  Future<void> _loadLists() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final categories = await CategoryService.instance.getCategories();
      final data = await ChecklistService.instance.getWeeklyChecklists();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        final names = categories.map((c) => c.name).toSet();
        for (final name in names) {
          if (!_seenCategories.contains(name)) {
            _expandedCategories.add(name);
          }
        }
        _expandedCategories.removeWhere((name) => !names.contains(name));
        _seenCategories
          ..clear()
          ..addAll(names);
        _weeklyChecklists = data;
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

  // ADD ITEM
  Future<void> _addItem() async {
    final checklist = _selectedChecklist;
    if (checklist == null) return;

    final categories = _categoryNames;
    if (categories.isEmpty) return;

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _ListItemDialog(categories: categories),
    );

    if (result == null || !mounted) return;

    try {
      await ChecklistService.instance.addItem(
        checklistId: checklist.id,
        category: result['category']!,
        name: result['name']!,
      );
      _expandedCategories.add(result['category']!);
      await _loadLists();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${result['name']} added to $_selectedWeekday')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not add item: $error')));
    }
  }

  // EDIT ITEM
  Future<void> _editItem(ChecklistItem item) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _EditItemDialog(initialName: item.name),
    );

    if (newName == null || !mounted) return;

    try {
      await ChecklistService.instance.updateItem(item.id, name: newName);
      await _loadLists();

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Item updated')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not update item: $error')));
    }
  }

  // DELETE ITEM
  Future<void> _deleteItem(ChecklistItem item, int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete item?'),
        content: Text('Remove "${item.name}" from $_selectedWeekday?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final checklistId = item.checklistId;
    final category = item.category;
    final name = item.name;

    try {
      await ChecklistService.instance.deleteItem(item.id);
      await _loadLists();

      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('$name deleted'),
            persist: false,
            duration: const Duration(seconds: 4),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                await ChecklistService.instance.addItem(
                  checklistId: checklistId,
                  category: category,
                  name: name,
                  position: index,
                );
                await _loadLists();
              },
            ),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not delete item: $error')));
    }
  }

  // DRAG-AND-DROP REORDERING
  Future<void> _reorderItems(
    String category,
    int oldIndex,
    int newIndex,
  ) async {
    final data = _selectedChecklistData;
    if (data == null) return;

    final categoryItems = List<ChecklistItem>.from(
      _groupedCurrentItems[category] ?? const [],
    );
    if (oldIndex < 0 || oldIndex >= categoryItems.length) return;

    var targetIndex = newIndex;
    targetIndex = targetIndex.clamp(0, categoryItems.length - 1);

    final moved = categoryItems.removeAt(oldIndex);
    categoryItems.insert(targetIndex, moved);

    setState(() {
      final otherItems = data.items
          .where((item) => item.category != category)
          .toList();
      final mergedItems = <ChecklistItem>[...otherItems, ...categoryItems];

      _weeklyChecklists = _weeklyChecklists.map((entry) {
        if (entry.checklist.id != data.checklist.id) return entry;
        return ChecklistWithItems(
          checklist: entry.checklist,
          items: mergedItems,
        );
      }).toList();
    });

    try {
      await ChecklistService.instance.reorderItems(
        checklistId: data.checklist.id,
        category: category,
        orderedItemIds: categoryItems.map((item) => item.id).toList(),
      );
    } catch (error) {
      await _loadLists();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not reorder items: $error')),
      );
    }
  }

  // TEMPLATE SELECTION SHEET
  Future<void> _showTemplates() async {
    final checklist = _selectedChecklist;
    if (checklist == null) return;

    final templates = await TemplateService.instance.getTemplates();
    if (!mounted) return;

    if (templates.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Create a template first.')));
      return;
    }

    final selectedTemplateId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Choose a template',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Select a ready-made checklist for $_selectedWeekday.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: _secondaryText,
                  ),
                ),
                const SizedBox(height: 16),
                ...templates.map((template) {
                  return Card(
                    elevation: 0,
                    child: ListTile(
                      leading: Icon(
                        Icons.layers_outlined,
                        color: _accent,
                      ),
                      title: Text(
                        template.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text('${template.itemCount} items'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.pop(sheetContext, template.id);
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );

    if (selectedTemplateId == null || !mounted) return;

    final template = templates.firstWhere(
      (entry) => entry.id == selectedTemplateId,
    );
    await _confirmTemplateAction(template);
  }

  // MERGE / REPLACE / CANCEL
  Future<void> _confirmTemplateAction(Template template) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(template.name),
        content: Text(
          'How would you like to apply this template to $_selectedWeekday?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'cancel'),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, 'merge'),
            child: const Text('Merge'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'replace'),
            child: const Text('Replace'),
          ),
        ],
      ),
    );

    if (action == null || action == 'cancel' || !mounted) return;

    await _applyTemplate(template, action);
  }

  Future<void> _applyTemplate(Template template, String action) async {
    final checklist = _selectedChecklist;
    if (checklist == null) return;

    try {
      final applied = await TemplateService.instance.applyTemplate(
        checklistId: checklist.id,
        templateId: template.id,
        replace: action == 'replace',
      );

      if (!applied) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This template could not be found.')),
        );
        return;
      }

      setState(() {
        _expandedCategories.addAll(_categoryNames);
      });
      await _loadLists();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action == 'merge'
                ? '${template.name} merged into $_selectedWeekday'
                : '${template.name} replaced $_selectedWeekday list',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not apply template: $error')),
      );
    }
  }

  Future<void> _openTemplates() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const TemplatesScreen()),
    );
    if (mounted) {
      await _loadLists();
    }
  }

  Future<void> _openStatistics() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const StatisticsScreen()),
    );
    if (mounted) {
      await _loadLists();
    }
  }

  Future<void> _openCategories() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const CategoriesScreen()),
    );
    if (mounted) {
      await _loadLists();
    }
  }

  void _openToday() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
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

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text(
          'DalaNa',
          style: TextStyle(fontFamily: 'GochiHand', fontSize: 27),
        ),
        actions: [
          IconButton(
            onPressed: _openCategories,
            icon: const Icon(Icons.category_outlined),
            tooltip: 'Manage categories',
          ),
          IconButton(
            onPressed: _openSettings,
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
              'My Lists',
              style: TextStyle(
                fontFamily: 'GochiHand',
                fontSize: 34,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Create and manage your bring-lists by weekday.',
              style: TextStyle(fontSize: 14, color: secondary),
            ),
            const SizedBox(height: 22),

            // WEEKDAY SELECTOR
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _weekdays.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final selected = index == _selectedDay;

                  return ChoiceChip(
                    label: Text(_weekdays[index].substring(0, 3)),
                    selected: selected,
                    showCheckmark: false,
                    onSelected: (_) {
                      setState(() {
                        _selectedDay = index;
                      });
                    },
                    labelStyle: TextStyle(
                      color: selected
                          ? theme.colorScheme.onPrimary
                          : theme.colorScheme.onSurface,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                    selectedColor: _accent,
                    backgroundColor: theme.colorScheme.surface,
                    side: BorderSide(
                      color: selected
                          ? _accent
                          : theme.colorScheme.outline,
                    ),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                  );
                },
              ),
            ),

            const SizedBox(height: 20),

            // SELECTED DAY CARD
            Card(
              color: theme.colorScheme.primaryContainer,
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 34,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedWeekday,
                            style: TextStyle(
                              fontFamily: 'GochiHand',
                              fontSize: 25,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                          Text(
                            'Choose your class checklist',
                            style: TextStyle(
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _showTemplates,
                      icon: const Icon(Icons.layers_outlined, size: 18),
                      label: const Text('Apply'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.onPrimaryContainer,
                        side: BorderSide(
                          color: theme.colorScheme.onPrimaryContainer
                              .withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            if (_loading)
              _buildLoadingCard()
            else if (_error != null)
              _buildErrorCard()
            else ...[
              for (final category in _categoryNames)
                _buildCategoryCard(
                  theme: theme,
                  category: category,
                  items: _groupedCurrentItems[category] ?? const [],
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _addItem,
                icon: const Icon(Icons.add),
                label: const Text(
                  'Add Item',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: theme.colorScheme.primaryContainer,
                  foregroundColor: theme.colorScheme.onPrimaryContainer,
                  shape: const StadiumBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 1,
        onDestinationSelected: (index) {
          if (index == 0) {
            _openToday();
          } else if (index == 2) {
            _openTemplates();
          } else if (index == 3) {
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

  Widget _buildLoadingCard() {
    return const Card(
      margin: EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: EdgeInsets.all(30),
        child: Center(
          child: SizedBox(
            width: 30,
            height: 30,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorCard() {
    final theme = Theme.of(context);
    final secondary = _secondaryText;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.error_outline, size: 40, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(
              'Could not load your lists.',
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
              onPressed: _loadLists,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryCard({
    required ThemeData theme,
    required String category,
    required List<ChecklistItem> items,
  }) {
    final expanded = _expandedCategories.contains(category);
    final accent = _accent;
    final secondary = _secondaryText;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedCategories.remove(category);
                } else {
                  _expandedCategories.add(category);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Icon(_categoryIcon(category), color: accent, size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '$category (${items.length})',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: theme.colorScheme.onSurface,
                  ),
                ],
              ),
            ),
          ),

          if (expanded) ...[
            Divider(
              height: 1,
              color: theme.colorScheme.outline.withValues(alpha: 0.35),
            ),

            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'No $category items yet.',
                  style: TextStyle(color: secondary),
                ),
              )
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                padding: EdgeInsets.zero,
                itemCount: items.length,
                onReorderItem: (oldIndex, newIndex) {
                  _reorderItems(category, oldIndex, newIndex);
                },
                itemBuilder: (context, index) {
                  final item = items[index];

                  return Column(
                    key: ValueKey('$category-${item.id}'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        dense: true,
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: Icon(Icons.drag_indicator, color: secondary),
                        ),
                        title: Text(
                          item.name,
                          style: TextStyle(color: theme.colorScheme.onSurface),
                        ),
                        onTap: () => _editItem(item),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit ${item.name}',
                              onPressed: () => _editItem(item),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: 'Delete ${item.name}',
                              onPressed: () => _deleteItem(item, index),
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.redAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (index != items.length - 1)
                        Divider(
                          height: 1,
                          indent: 48,
                          color: theme.colorScheme.outline.withValues(
                            alpha: 0.15,
                          ),
                        ),
                    ],
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}

// ADD ITEM DIALOG
class _ListItemDialog extends StatefulWidget {
  const _ListItemDialog({required this.categories});

  final List<String> categories;

  @override
  State<_ListItemDialog> createState() => _ListItemDialogState();
}

class _ListItemDialogState extends State<_ListItemDialog> {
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
        _error = 'Please enter an item name.';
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
                  (category) => DropdownMenuItem(
                    value: category,
                    child: Text(category),
                  ),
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

class _EditItemDialog extends StatefulWidget {
  const _EditItemDialog({required this.initialName});

  final String initialName;

  @override
  State<_EditItemDialog> createState() => _EditItemDialogState();
}

class _EditItemDialogState extends State<_EditItemDialog> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, trimmed);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit item'),
      content: TextField(
        controller: _nameController,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Item name'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
