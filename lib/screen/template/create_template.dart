
import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

class CreateTemplateScreen extends StatefulWidget {
  const CreateTemplateScreen({super.key});

  @override
  State<CreateTemplateScreen> createState() =>
      _CreateTemplateScreenState();
}

class _CreateTemplateScreenState extends State<CreateTemplateScreen> {
  final _nameController = TextEditingController();

  static const List<String> _categories = [
    'Books',
    'Papers',
    'Equipment',
  ];

  static const Map<String, IconData> _categoryIcons = {
    'Books': Icons.menu_book_outlined,
    'Papers': Icons.description_outlined,
    'Equipment': Icons.medical_services_outlined,
  };

  String _selectedCategory = 'Books';

  final Map<String, List<String>> _items = {
    'Books': [],
    'Papers': [],
    'Equipment': [],
  };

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

  int get _totalItems {
    return _items.values.fold<int>(
      0,
      (total, categoryItems) => total + categoryItems.length,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  // ADD OR EDIT AN ITEM
  Future<void> _showItemDialog({
    String? existingItem,
    String? existingCategory,
  }) async {
    final controller = TextEditingController(
      text: existingItem ?? '',
    );

    String selectedCategory =
        existingCategory ?? _selectedCategory;

    final isEditing = existingItem != null;

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);

        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                isEditing ? 'Edit Item' : 'Add Item',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Item name',
                      hintText: 'e.g. Fundamentals of Nursing',
                      prefixIcon: Icon(Icons.edit_outlined),
                    ),
                    onSubmitted: (_) {
                      final name = controller.text.trim();

                      if (name.isNotEmpty) {
                        Navigator.pop(
                          dialogContext,
                          {
                            'name': name,
                            'category': selectedCategory,
                          },
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Category',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCategory,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(
                        Icons.category_outlined,
                      ),
                    ),
                    items: _categories.map((category) {
                      return DropdownMenuItem(
                        value: category,
                        child: Text(category),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() {
                          selectedCategory = value;
                        });
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final name = controller.text.trim();

                    if (name.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Please enter an item name.',
                          ),
                        ),
                      );
                      return;
                    }

                    Navigator.pop(
                      dialogContext,
                      {
                        'name': name,
                        'category': selectedCategory,
                      },
                    );
                  },
                  child: Text(isEditing ? 'Save Changes' : 'Add Item'),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();

    if (!mounted || result == null) return;

    setState(() {
      final newName = result['name']!;
      final newCategory = result['category']!;

      if (isEditing) {
        _items[existingCategory]!.remove(existingItem);
      }

      _items[newCategory]!.add(newName);
      _selectedCategory = newCategory;
    });
  }

  // DELETE AN ITEM
  Future<void> _deleteItem(
    String category,
    String item,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Remove Item?'),
          content: Text(
            'Are you sure you want to remove "$item" from this template?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Remove'),
            ),
          ],
        );
      },
    );

    if (confirm == true && mounted) {
      setState(() {
        _items[category]!.remove(item);
      });
    }
  }

  // SAVE TEMPLATE
  void _saveTemplate() {
    final templateName = _nameController.text.trim();

    if (templateName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a template name.'),
        ),
      );
      return;
    }

    if (_totalItems == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one item.'),
        ),
      );
      return;
    }

    final templateData = <String, dynamic>{
      'name': templateName,
      'items': {
        for (final category in _categories)
          category: List<String>.from(_items[category]!),
      },
    };

    Navigator.pop(context, templateData);
  }

  // PREVIEW TEMPLATE
  void _showPreview() {
    final name = _nameController.text.trim().isEmpty
        ? 'Untitled Template'
        : _nameController.text.trim();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Template Preview',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: _accent(theme),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    name,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$_totalItems items included',
                    style: TextStyle(
                      color: _secondaryText(theme),
                    ),
                  ),
                  const SizedBox(height: 20),
                  for (final category in _categories) ...[
                    Row(
                      children: [
                        Icon(
                          _categoryIcons[category],
                          color: _accent(theme),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          category,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${_items[category]!.length}',
                          style: TextStyle(
                            color: _secondaryText(theme),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_items[category]!.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 34,
                          bottom: 12,
                        ),
                        child: Text(
                          'No items added',
                          style: TextStyle(
                            color: _secondaryText(theme),
                          ),
                        ),
                      )
                    else
                      ..._items[category]!.asMap().entries.map(
                        (entry) {
                          return Padding(
                            padding: const EdgeInsets.only(
                              left: 34,
                              bottom: 9,
                            ),
                            child: Row(
                              children: [
                                Text(
                                  '${entry.key + 1}.',
                                  style: TextStyle(
                                    color: _secondaryText(theme),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(entry.value),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = _accent(theme);
    final secondary = _secondaryText(theme);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'DalaNa',
          style: TextStyle(
            fontFamily: 'GochiHand',
            fontSize: 27,
          ),
        ),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
        ),
      ),

      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              'Create Template',
              style: TextStyle(
                fontFamily: 'GochiHand',
                fontSize: 34,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Build a reusable checklist for your school routine.',
              style: TextStyle(
                color: secondary,
                fontSize: 14,
              ),
            ),

            const SizedBox(height: 24),

            // TEMPLATE NAME
            Text(
              'Template Name',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                hintText: 'e.g. Class Day Essentials',
                prefixIcon: Icon(Icons.edit_note_outlined),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),

            const SizedBox(height: 26),

            // ITEM LIST HEADING
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Template Items',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  '$_totalItems items',
                  style: TextStyle(
                    color: secondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Add the materials you want to include in this template.',
              style: TextStyle(
                color: secondary,
                fontSize: 13,
              ),
            ),

            const SizedBox(height: 16),

            // CATEGORY SELECTOR
            DropdownButtonFormField<String>(
              initialValue: _selectedCategory,
              decoration: const InputDecoration(
                labelText: 'Add item under',
                prefixIcon: Icon(Icons.category_outlined),
              ),
              items: _categories.map((category) {
                return DropdownMenuItem(
                  value: category,
                  child: Text(category),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedCategory = value;
                  });
                }
              },
            ),

            const SizedBox(height: 10),

            // ADD ITEM BUTTON
            OutlinedButton.icon(
              onPressed: () => _showItemDialog(),
              icon: const Icon(Icons.add),
              label: const Text('Add Item'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: accent,
                side: BorderSide(color: accent),
              ),
            ),

            const SizedBox(height: 20),

            // NUMBERED ITEM LIST, GROUPED BY CATEGORY
            for (final category in _categories)
              if (_items[category]!.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(
                    top: 8,
                    bottom: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _categoryIcons[category],
                        color: accent,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        category,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_items[category]!.length} items',
                        style: TextStyle(
                          color: secondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Card(
                  elevation: 0,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (int index = 0;
                          index < _items[category]!.length;
                          index++) ...[
                        if (index > 0)
                          Divider(
                            height: 1,
                            color: theme.colorScheme.outline
                                .withValues(alpha: 0.2),
                          ),
                        ListTile(
                          leading: CircleAvatar(
                            radius: 15,
                            backgroundColor:
                                theme.colorScheme.primaryContainer,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: theme.colorScheme
                                    .onPrimaryContainer,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          title: Text(
                            _items[category]![index],
                            style: const TextStyle(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Item options',
                            onSelected: (action) {
                              final item = _items[category]![index];

                              if (action == 'edit') {
                                _showItemDialog(
                                  existingItem: item,
                                  existingCategory: category,
                                );
                              } else if (action == 'delete') {
                                _deleteItem(category, item);
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    Icon(Icons.edit_outlined),
                                    SizedBox(width: 10),
                                    Text('Edit'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                    ),
                                    SizedBox(width: 10),
                                    Text('Delete'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

            if (_totalItems == 0)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 28,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: theme.colorScheme.outline
                        .withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.playlist_add_outlined,
                      size: 38,
                      color: secondary,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No items added yet',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Your numbered checklist will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: secondary),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 24),

            // PREVIEW CARD
            Card(
              elevation: 0,
              color: theme.colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(
                      Icons.layers_outlined,
                      size: 30,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _nameController.text.trim().isEmpty
                                ? 'Your template name'
                                : _nameController.text.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$_totalItems ${_totalItems == 1 ? 'item' : 'items'}',
                            style: TextStyle(
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _showPreview,
                      tooltip: 'Preview template',
                      icon: Icon(
                        Icons.visibility_outlined,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 22),

            // SAVE TEMPLATE
            FilledButton.icon(
              onPressed: _saveTemplate,
              icon: const Icon(Icons.save_outlined),
              label: const Text(
                'Save Template',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
              ),
            ),

            const SizedBox(height: 10),

            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
