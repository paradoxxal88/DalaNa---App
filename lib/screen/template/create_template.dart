import 'package:flutter/material.dart';

import '../../models/app_categories.dart';
import '../../models/category.dart';
import '../../models/template.dart';
import '../../services/category_service.dart';
import '../../theme/app_colors.dart';

class CreateTemplateScreen extends StatefulWidget {
  const CreateTemplateScreen({super.key, this.initialTemplate});

  final Template? initialTemplate;

  @override
  State<CreateTemplateScreen> createState() => _CreateTemplateScreenState();
}

class _CreateTemplateScreenState extends State<CreateTemplateScreen> {
  final _nameController = TextEditingController();

  List<Category> _categories = const [];
  bool _loading = true;
  Object? _error;
  String _selectedCategory = '';

  final Map<String, List<String>> _items = {};

  bool get _isEditing => widget.initialTemplate != null;

  List<String> get _categoryNames => _categories.map((c) => c.name).toList();

  @override
  void initState() {
    super.initState();
    final template = widget.initialTemplate;
    if (template != null) {
      _nameController.text = template.name;
    }
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    try {
      final categories = await CategoryService.instance.getCategories();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _items.clear();
        final template = widget.initialTemplate;
        final templateByKey = <String, List<String>>{};
        if (template != null) {
          for (final item in template.items) {
            final key = CategoryService.normalizeKey(item.category);
            templateByKey.putIfAbsent(key, () => []).add(item.name);
          }
        }
        for (final category in categories) {
          final key = CategoryService.normalizeKey(category.name);
          _items[category.name] = List<String>.from(templateByKey.remove(key) ?? const []);
        }
        // Preserve any template items whose category no longer exists.
        for (final entry in templateByKey.entries) {
          final key = entry.key;
          final name = entry.value.isNotEmpty
              ? CategoryService.normalizeName(
                  template!.items.firstWhere(
                    (i) => CategoryService.normalizeKey(i.category) == key,
                  ).category,
                )
              : key;
          _items[name] = List<String>.from(entry.value);
          if (!_categories.any((c) => CategoryService.normalizeKey(c.name) == key)) {
            _categories = [
              ..._categories,
              Category(
                id: -1,
                name: name,
                nameNormalized: key,
                position: _categories.length,
                userId: 'local',
                createdAt: DateTime.now().toUtc(),
                updatedAt: DateTime.now().toUtc(),
              ),
            ];
          }
        }
        _selectedCategory = _categoryNames.isNotEmpty ? _categoryNames.first : '';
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

  Color get _accent => AppColors.lightDarkPrimaryBlue;

  Color get _secondaryText => AppColors.lightSecondaryText;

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
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) {
        return _TemplateItemDialog(
          existingItem: existingItem,
          existingCategory: existingCategory,
          categories: _categoryNames,
          initialCategory: _selectedCategory,
        );
      },
    );

    if (!mounted || result == null) return;

    setState(() {
      final newName = result['name']!;
      final newCategory = result['category']!;

      if (existingItem != null && existingCategory != null) {
        _items[existingCategory]!.remove(existingItem);
      }

      _items.putIfAbsent(newCategory, () => []);
      _items[newCategory]!.add(newName);
      _selectedCategory = newCategory;
    });
  }

  // DELETE AN ITEM
  Future<void> _deleteItem(String category, String item) async {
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
        const SnackBar(content: Text('Please enter a template name.')),
      );
      return;
    }

    if (_totalItems == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least one item.')),
      );
      return;
    }

    final templateData = <String, dynamic>{
      'name': templateName,
      'items': {
        for (final category in _categoryNames)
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
                      color: _accent,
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
                    style: TextStyle(color: _secondaryText),
                  ),
                  const SizedBox(height: 20),
                  for (final category in _categoryNames) ...[
                    Row(
                      children: [
                        Icon(AppCategories.iconFor(category), color: _accent),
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
                          style: TextStyle(color: _secondaryText),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_items[category]!.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 34, bottom: 12),
                        child: Text(
                          'No items added',
                          style: TextStyle(color: _secondaryText),
                        ),
                      )
                    else
                      ..._items[category]!.asMap().entries.map((entry) {
                        return Padding(
                          padding: const EdgeInsets.only(left: 34, bottom: 9),
                          child: Row(
                            children: [
                              Text(
                                '${entry.key + 1}.',
                                style: TextStyle(color: _secondaryText),
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Text(entry.value)),
                            ],
                          ),
                        );
                      }),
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
    final accent = _accent;
    final secondary = _secondaryText;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'DalaNa',
          style: TextStyle(fontFamily: 'GochiHand', fontSize: 27),
        ),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
        ),
      ),

      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Could not load categories: $_error'),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _loading = true;
                            _error = null;
                          });
                          _loadCategories();
                        },
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              _isEditing ? 'Edit Template' : 'Create Template',
              style: TextStyle(
                fontFamily: 'GochiHand',
                fontSize: 34,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _isEditing
                  ? 'Update this reusable checklist for your school routine.'
                  : 'Build a reusable checklist for your school routine.',
              style: TextStyle(color: secondary, fontSize: 14),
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
              style: TextStyle(color: secondary, fontSize: 13),
            ),

            const SizedBox(height: 16),

            // CATEGORY SELECTOR
            DropdownButtonFormField<String>(
              initialValue: _selectedCategory,
              decoration: const InputDecoration(
                labelText: 'Add item under',
                prefixIcon: Icon(Icons.category_outlined),
              ),
              items: _categoryNames.map((category) {
                return DropdownMenuItem(value: category, child: Text(category));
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
            for (final category in _categoryNames)
              if (_items[category]!.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Row(
                    children: [
                      Icon(AppCategories.iconFor(category), color: accent),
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
                        style: TextStyle(color: secondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Card(
                  elevation: 0,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (
                        int index = 0;
                        index < _items[category]!.length;
                        index++
                      ) ...[
                        if (index > 0)
                          Divider(
                            height: 1,
                            color: theme.colorScheme.outline.withValues(
                              alpha: 0.2,
                            ),
                          ),
                        ListTile(
                          leading: CircleAvatar(
                            radius: 15,
                            backgroundColor: theme.colorScheme.primaryContainer,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: theme.colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          title: Text(
                            _items[category]![index],
                            style: const TextStyle(fontWeight: FontWeight.w500),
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
                    color: theme.colorScheme.outline.withValues(alpha: 0.3),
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
              label: Text(
                _isEditing ? 'Save Changes' : 'Save Template',
                style: TextStyle(fontWeight: FontWeight.bold),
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

class _TemplateItemDialog extends StatefulWidget {
  final String? existingItem;
  final String? existingCategory;
  final List<String> categories;
  final String initialCategory;

  const _TemplateItemDialog({
    this.existingItem,
    this.existingCategory,
    required this.categories,
    required this.initialCategory,
  });

  @override
  State<_TemplateItemDialog> createState() => _TemplateItemDialogState();
}

class _TemplateItemDialogState extends State<_TemplateItemDialog> {
  late final TextEditingController _controller;
  late String _selectedCategory;

  bool get _isEditing => widget.existingItem != null;

  @override
  void initState() {
    super.initState();

    _controller = TextEditingController(text: widget.existingItem ?? '');

    final initial = widget.existingCategory ?? widget.initialCategory;
    _selectedCategory = widget.categories.contains(initial)
        ? initial
        : (widget.categories.isNotEmpty ? widget.categories.first : initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final name = _controller.text.trim();

    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter an item name.')),
      );
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, {'name': name, 'category': _selectedCategory});
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEditing ? 'Edit Item' : 'Add Item'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Item name',
              hintText: 'e.g. Fundamentals of Nursing',
              prefixIcon: Icon(Icons.edit_outlined),
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 18),
          const Text('Category', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedCategory,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.category_outlined),
            ),
            items: widget.categories.map((category) {
              return DropdownMenuItem(value: category, child: Text(category));
            }).toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _selectedCategory = value;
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
          onPressed: _save,
          child: Text(_isEditing ? 'Save Changes' : 'Add Item'),
        ),
      ],
    );
  }
}
