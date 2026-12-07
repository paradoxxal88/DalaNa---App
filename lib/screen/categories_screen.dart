import 'package:flutter/material.dart';

import '../models/app_categories.dart';
import '../models/category.dart';
import '../services/category_service.dart';
import '../theme/app_colors.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  bool _loading = true;
  Object? _error;
  List<Category> _categories = const [];

  Color get _accent => AppColors.lightDarkPrimaryBlue;

  Color get _secondaryText => AppColors.lightSecondaryText;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final categories = await CategoryService.instance.getCategories();
      if (!mounted) return;
      setState(() {
        _categories = categories;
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

  Future<void> _addCategory() async {
    final name = await _showNameDialog(title: 'Add category', actionLabel: 'Add');
    if (name == null || !mounted) return;
    try {
      await CategoryService.instance.createCategory(name);
      await _loadCategories();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Category "$name" added')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(error))),
      );
    }
  }

  Future<void> _renameCategory(Category category) async {
    final name = await _showNameDialog(
      title: 'Rename category',
      actionLabel: 'Save',
      initialName: category.name,
    );
    if (name == null || !mounted) return;
    try {
      await CategoryService.instance.renameCategory(category.id, name);
      await _loadCategories();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Category renamed')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(error))),
      );
    }
  }

  Future<void> _deleteCategory(Category category) async {
    if (_categories.length <= 1) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Cannot delete category'),
          content: const Text(
            'This is the last remaining category. DalaNa needs at least one category '
            'so checklist and template items always have a place to belong.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    final impact = await CategoryService.instance.getCategoryImpact(category.id);
    if (!mounted) return;

    final result = await showDialog<_DeleteCategoryResult>(
      context: context,
      builder: (dialogContext) => _DeleteCategoryDialog(
        category: category,
        categories: _categories.where((c) => c.id != category.id).toList(),
        impact: impact,
      ),
    );

    if (result == null || !mounted) return;

    try {
      await CategoryService.instance.deleteCategory(
        category.id,
        mode: result.mode,
        targetCategoryId: result.targetCategoryId,
      );
      await _loadCategories();
      if (!mounted) return;
      final message = result.mode == CategoryDeleteMode.move
          ? 'Category deleted and items moved'
          : 'Category and its live items deleted';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(error))),
      );
    }
  }

  Future<String?> _showNameDialog({
    required String title,
    required String actionLabel,
    String initialName = '',
  }) async {
    final controller = TextEditingController(text: initialName);
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            void submit() {
              final name = CategoryService.normalizeName(controller.text);
              if (name.isEmpty) {
                setDialogState(() => error = 'Please enter a category name.');
                return;
              }
              FocusManager.instance.primaryFocus?.unfocus();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (dialogContext.mounted) Navigator.pop(dialogContext, name);
              });
            }

            return AlertDialog(
              title: Text(title),
              content: TextField(
                controller: controller,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Category name',
                  hintText: 'e.g. Clinical Tools',
                  errorText: error,
                ),
                onChanged: (_) {
                  if (error != null) setDialogState(() => error = null);
                },
                onSubmitted: (_) => submit(),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(onPressed: submit, child: Text(actionLabel)),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    return result;
  }

  String _friendlyError(Object error) {
    final text = error.toString();
    if (text.contains('already exists')) {
      return 'A category with this name already exists.';
    }
    if (text.contains('final remaining category')) {
      return 'You cannot delete the last remaining category.';
    }
    return 'Something went wrong. Please try again.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = _secondaryText;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text(
          'Categories',
          style: TextStyle(fontWeight: FontWeight.w700),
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
                          Icon(Icons.error_outline, size: 40, color: theme.colorScheme.error),
                          const SizedBox(height: 12),
                          Text('Could not load categories.', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _loadCategories,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      Text(
                        'Manage categories used across Home, My Lists, and Templates.',
                        style: TextStyle(fontSize: 14, color: secondary),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _addCategory,
                        icon: const Icon(Icons.add),
                        label: const Text('Add Category'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          shape: const StadiumBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Card(
                        elevation: 0,
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < _categories.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  indent: 56,
                                  color: theme.colorScheme.outline.withValues(alpha: 0.2),
                                ),
                              _buildCategoryTile(theme, secondary, _categories[i]),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Renaming a category updates live checklist and template items. '
                        'Deleting a category never changes historical statistics snapshots.',
                        style: TextStyle(fontSize: 12, color: secondary, height: 1.4),
                      ),
                    ],
                  ),
      ),
    );
  }

  Widget _buildCategoryTile(ThemeData theme, Color secondary, Category category) {
    final isLast = _categories.length <= 1;
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(AppCategories.iconFor(category.name), color: _accent),
      ),
      title: Text(category.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        isLast ? 'Last remaining category' : 'Shared across all checklists',
        style: TextStyle(fontSize: 12, color: secondary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Rename ${category.name}',
            onPressed: () => _renameCategory(category),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: isLast ? 'Cannot delete last category' : 'Delete ${category.name}',
            onPressed: () => _deleteCategory(category),
            icon: Icon(
              Icons.delete_outline,
              color: isLast ? secondary : Colors.redAccent,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeleteCategoryResult {
  const _DeleteCategoryResult({required this.mode, this.targetCategoryId});

  final CategoryDeleteMode mode;
  final int? targetCategoryId;
}

class _DeleteCategoryDialog extends StatefulWidget {
  const _DeleteCategoryDialog({
    required this.category,
    required this.categories,
    required this.impact,
  });

  final Category category;
  final List<Category> categories;
  final CategoryImpact impact;

  @override
  State<_DeleteCategoryDialog> createState() => _DeleteCategoryDialogState();
}

class _DeleteCategoryDialogState extends State<_DeleteCategoryDialog> {
  CategoryDeleteMode _mode = CategoryDeleteMode.move;
  int? _targetCategoryId;

  @override
  void initState() {
    super.initState();
    _targetCategoryId = widget.categories.isNotEmpty ? widget.categories.first.id : null;
  }

  bool get _canConfirm {
    if (_mode == CategoryDeleteMode.deleteItems) return true;
    return _targetCategoryId != null;
  }

  @override
  Widget build(BuildContext context) {
    final impact = widget.impact;
    return AlertDialog(
      title: Text('Delete "${widget.category.name}"?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This affects ${impact.checklistItems} checklist item(s) and '
              '${impact.templateItems} template item(s). Historical statistics '
              'snapshots will keep their original category values.',
            ),
            const SizedBox(height: 16),
            RadioGroup<CategoryDeleteMode>(
              groupValue: _mode,
              onChanged: (value) => setState(() => _mode = value!),
              child: Column(
                children: [
                  const RadioListTile<CategoryDeleteMode>(
                    value: CategoryDeleteMode.move,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Move live items to another category'),
                  ),
                  if (_mode == CategoryDeleteMode.move)
                    Padding(
                      padding: const EdgeInsets.only(left: 40, bottom: 8),
                      child: DropdownButtonFormField<int>(
                        initialValue: _targetCategoryId,
                        decoration: const InputDecoration(labelText: 'Move to'),
                        items: widget.categories
                            .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                            .toList(),
                        onChanged: (value) => setState(() => _targetCategoryId = value),
                      ),
                    ),
                  const RadioListTile<CategoryDeleteMode>(
                    value: CategoryDeleteMode.deleteItems,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Delete live items in this category'),
                    subtitle: Text(
                      'Live checklist and template items will be removed. Historical snapshots stay unchanged.',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _canConfirm
              ? () => Navigator.pop(
                    context,
                    _DeleteCategoryResult(mode: _mode, targetCategoryId: _targetCategoryId),
                  )
              : null,
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          child: Text(
            _mode == CategoryDeleteMode.move
                ? 'Move items and delete'
                : 'Delete items and category',
          ),
        ),
      ],
    );
  }
}
