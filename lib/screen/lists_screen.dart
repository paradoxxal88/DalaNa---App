
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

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

  static const List<String> _categories = [
    'Books',
    'Papers',
    'Equipment',
  ];

  int _selectedDay = 0;

  final Map<String, Map<String, List<String>>> _weekdayLists = {
    'Monday': {
      'Books': ['Fundamentals of Nursing', 'Anatomy and Physiology'],
      'Papers': ['Nursing notes', 'Case study'],
      'Equipment': ['Stethoscope', 'Blood pressure cuff', 'Penlight'],
    },
    'Tuesday': {
      'Books': ['Pharmacology textbook'],
      'Papers': ['Lecture handouts'],
      'Equipment': ['Stethoscope', 'Medical scissors'],
    },
    'Wednesday': {
      'Books': [],
      'Papers': [],
      'Equipment': [],
    },
    'Thursday': {
      'Books': [],
      'Papers': [],
      'Equipment': [],
    },
    'Friday': {
      'Books': [],
      'Papers': [],
      'Equipment': [],
    },
    'Saturday': {
      'Books': [],
      'Papers': [],
      'Equipment': [],
    },
  };

  final Set<String> _expandedCategories = {
    'Books',
    'Papers',
    'Equipment',
  };

  final Map<String, Map<String, List<String>>> _templates = {
    'Class Day Essentials': {
      'Books': [
        'Fundamentals of Nursing',
        'Anatomy and Physiology',
      ],
      'Papers': [
        'Nursing notes',
        'Case study',
      ],
      'Equipment': [
        'Stethoscope',
        'Blood pressure cuff',
        'Penlight',
      ],
    },
    'Laboratory Day': {
      'Books': [
        'Laboratory manual',
        'Related textbook',
      ],
      'Papers': [
        'Laboratory worksheet',
        'Lab notes',
      ],
      'Equipment': [
        'Lab gown',
        'Gloves',
        'Stethoscope',
        'Pen',
      ],
    },
    'Duty Day Essentials': {
      'Books': [
        'Nursing reference book',
      ],
      'Papers': [
        'Patient care plan',
        'Duty notes',
        'Clinical forms',
      ],
      'Equipment': [
        'Stethoscope',
        'Watch with second hand',
        'Penlight',
        'Medical scissors',
        'Ballpen',
      ],
    },
  };

  String get _selectedWeekday => _weekdays[_selectedDay];

  Map<String, List<String>> get _currentList =>
      _weekdayLists[_selectedWeekday]!;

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

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'Books':
        return Icons.menu_book_outlined;
      case 'Papers':
        return Icons.description_outlined;
      default:
        return Icons.medical_services_outlined;
    }
  }

  // ADD ITEM
  Future<void> _addItem() async {
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _ListItemDialog(),
    );

    if (result == null || !mounted) return;

    setState(() {
      _currentList[result['category']]!.add(result['name']!);
      _expandedCategories.add(result['category']!);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${result['name']} added to $_selectedWeekday'),
      ),
    );
  }

  // EDIT ITEM
  Future<void> _editItem(String category, int index) async {
    final oldName = _currentList[category]![index];
    final controller = TextEditingController(text: oldName);

    final newName = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Edit item'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Item name',
            ),
            onSubmitted: (value) {
              final trimmed = value.trim();
              if (trimmed.isNotEmpty) {
                Navigator.pop(dialogContext, trimmed);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final trimmed = controller.text.trim();
                if (trimmed.isNotEmpty) {
                  Navigator.pop(dialogContext, trimmed);
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    controller.dispose();

    if (newName == null || !mounted) return;

    setState(() {
      _currentList[category]![index] = newName;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Item updated')),
    );
  }

  // DELETE ITEM
  Future<void> _deleteItem(String category, int index) async {
    final item = _currentList[category]![index];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete item?'),
        content: Text('Remove "$item" from $_selectedWeekday?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _currentList[category]!.removeAt(index);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$item deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            setState(() {
              final list = _currentList[category]!;
              list.insert(
                index.clamp(0, list.length),
                item,
              );
            });
          },
        ),
      ),
    );
  }

  // DRAG-AND-DROP REORDERING
  void _reorderItems(
    String category,
    int oldIndex,
    int newIndex,
  ) {
    setState(() {
      final items = _currentList[category]!;

      final item = items.removeAt(oldIndex);
      items.insert(newIndex, item);
    });
  }

  // TEMPLATE SELECTION SHEET
  Future<void> _showTemplates() async {
    final selectedTemplate = await showModalBottomSheet<String>(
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
                    color: _secondaryText(theme),
                  ),
                ),
                const SizedBox(height: 16),
                ..._templates.keys.map((templateName) {
                  return Card(
                    elevation: 0,
                    child: ListTile(
                      leading: Icon(
                        Icons.layers_outlined,
                        color: _accent(theme),
                      ),
                      title: Text(
                        templateName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        '${_templateItemCount(templateName)} items',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.pop(sheetContext, templateName);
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

    if (selectedTemplate == null || !mounted) return;

    await _confirmTemplateAction(selectedTemplate);
  }

  int _templateItemCount(String templateName) {
    return _templates[templateName]!.values.fold<int>(
      0,
      (total, items) => total + items.length,
    );
  }

  // MERGE / REPLACE / CANCEL
  Future<void> _confirmTemplateAction(String templateName) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(templateName),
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

    _applyTemplate(templateName, action);
  }

  void _applyTemplate(String templateName, String action) {
    final template = _templates[templateName]!;

    setState(() {
      if (action == 'replace') {
        for (final category in _categories) {
          _currentList[category] = List<String>.from(
            template[category] ?? [],
          );
        }
      } else {
        for (final category in _categories) {
          final existingItems = _currentList[category]!;
          final templateItems = template[category] ?? [];

          for (final item in templateItems) {
            if (!existingItems.contains(item)) {
              existingItems.add(item);
            }
          }
        }
      }

      _expandedCategories.addAll(_categories);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          action == 'merge'
              ? '$templateName merged into $_selectedWeekday'
              : '$templateName replaced $_selectedWeekday list',
        ),
      ),
    );
  }

  void _openToday() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  void _showComingSoon() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('This section is coming soon'),
      ),
    );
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
          style: TextStyle(
            fontFamily: 'GochiHand',
            fontSize: 27,
          ),
        ),
        actions: [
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
              style: TextStyle(
                fontSize: 14,
                color: secondary,
              ),
            ),
            const SizedBox(height: 22),

            // WEEKDAY SELECTOR
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _weekdays.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: 8),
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
                      fontWeight: selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                    selectedColor: _accent(theme),
                    backgroundColor: theme.colorScheme.surface,
                    side: BorderSide(
                      color: selected
                          ? _accent(theme)
                          : theme.colorScheme.outline,
                    ),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                    ),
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
                      icon: const Icon(
                        Icons.layers_outlined,
                        size: 18,
                      ),
                      label: const Text('Apply'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor:
                            theme.colorScheme.onPrimaryContainer,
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

            for (final category in _categories)
              _buildCategoryCard(
                theme: theme,
                category: category,
                items: _currentList[category]!,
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
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 1,
        onDestinationSelected: (index) {
          if (index == 0) {
            _openToday();
          } else if (index == 2) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const TemplatesScreen(),
              ),
            );
          } else if (index == 3) {
            _showComingSoon();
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

  Widget _buildCategoryCard({
    required ThemeData theme,
    required String category,
    required List<String> items,
  }) {
    final expanded = _expandedCategories.contains(category);
    final accent = _accent(theme);
    final secondary = _secondaryText(theme);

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
                  Icon(
                    _categoryIcon(category),
                    color: accent,
                    size: 26,
                  ),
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
                    key: ValueKey('$category-$index-$item'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        dense: true,
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: Icon(
                            Icons.drag_indicator,
                            color: secondary,
                          ),
                        ),
                        title: Text(
                          item,
                          style: TextStyle(
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        onTap: () => _editItem(category, index),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit $item',
                              onPressed: () =>
                                  _editItem(category, index),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: 'Delete $item',
                              onPressed: () =>
                                  _deleteItem(category, index),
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
                          color: theme.colorScheme.outline
                              .withValues(alpha: 0.15),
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
  const _ListItemDialog();

  @override
  State<_ListItemDialog> createState() => _ListItemDialogState();
}

class _ListItemDialogState extends State<_ListItemDialog> {
  final TextEditingController _nameController =
      TextEditingController();

  String _category = 'Books';
  String? _error;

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

    Navigator.pop(
      context,
      {
        'name': name,
        'category': _category,
      },
    );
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
            decoration: const InputDecoration(
              labelText: 'Category',
            ),
            items: const [
              DropdownMenuItem(
                value: 'Books',
                child: Text('Books'),
              ),
              DropdownMenuItem(
                value: 'Papers',
                child: Text('Papers'),
              ),
              DropdownMenuItem(
                value: 'Equipment',
                child: Text('Equipment'),
              ),
            ],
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
        FilledButton(
          onPressed: _submit,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
