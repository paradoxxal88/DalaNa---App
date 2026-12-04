import 'package:flutter/material.dart';

import '../../models/app_categories.dart';
import '../../models/template.dart';
import '../../services/template_service.dart';
import '../../theme/app_colors.dart';
import '../lists_screen.dart';
import '../statistics_screen.dart';
import 'create_template.dart';

class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({super.key});

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  static const List<String> _categories = AppCategories.values;

  bool _loading = true;
  Object? _error;
  List<Template> _templates = const [];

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

  @override
  void initState() {
    super.initState();
    _loadTemplates();
  }

  Future<void> _loadTemplates() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final templates = await TemplateService.instance.getTemplates();
      if (!mounted) return;
      setState(() {
        _templates = templates;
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

  // CREATE TEMPLATE
  Future<void> _createTemplate() async {
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (context) => const CreateTemplateScreen()),
    );

    if (!mounted || result == null) return;
    await _saveTemplateResult(result);
  }

  // EDIT TEMPLATE
  Future<void> _editTemplate(Template template) async {
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (context) => CreateTemplateScreen(initialTemplate: template),
      ),
    );

    if (!mounted || result == null) return;
    await _saveTemplateResult(result, templateId: template.id);
  }

  Future<void> _saveTemplateResult(
    Map<String, dynamic> result, {
    int? templateId,
  }) async {
    final templateName = result['name'] as String;
    final rawItems = result['items'] as Map<String, dynamic>;

    final templateItems = <String, List<String>>{
      for (final category in _categories)
        category: List<String>.from(rawItems[category] as List),
    };

    try {
      final saved = templateId == null
          ? await TemplateService.instance.addTemplate(
              templateName,
              templateItems,
            )
          : await TemplateService.instance.updateTemplate(
              templateId,
              templateName,
              templateItems,
            );

      if (!saved) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('A template with this name already exists.'),
          ),
        );
        return;
      }

      await _loadTemplates();
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            templateId == null
                ? '$templateName was saved successfully!'
                : '$templateName was updated successfully!',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save template: $error')),
      );
    }
  }

  // REVIEW TEMPLATE
  Future<void> _reviewTemplate(Template template) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final secondary = _secondaryText(theme);
        final grouped = template.itemsByCategory;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    template.name,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${template.itemCount} items in this template',
                    style: TextStyle(color: secondary),
                  ),
                  const SizedBox(height: 20),
                  for (final category in _categories) ...[
                    Row(
                      children: [
                        Icon(_categoryIcon(category), color: _accent(theme)),
                        const SizedBox(width: 10),
                        Text(
                          category,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${grouped[category]?.length ?? 0}',
                          style: TextStyle(
                            color: secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if ((grouped[category] ?? const []).isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 34, bottom: 12),
                        child: Text(
                          'No items',
                          style: TextStyle(color: secondary),
                        ),
                      )
                    else
                      ...(grouped[category] ?? const []).map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(left: 34, bottom: 9),
                          child: Row(
                            children: [
                              Icon(Icons.circle, size: 7, color: secondary),
                              const SizedBox(width: 10),
                              Expanded(child: Text(item.name)),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext, 'delete');
                          },
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Delete'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext, 'edit');
                          },
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Edit Template'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (!mounted || action == null) return;

    if (action == 'edit') {
      await _editTemplate(template);
    } else if (action == 'delete') {
      await _deleteTemplate(template);
    }
  }

  Future<void> _deleteTemplate(Template template) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete template?'),
        content: Text(
          'Remove "${template.name}" from your templates? '
          'Lists that already used it will not be changed.',
        ),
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

    try {
      await TemplateService.instance.deleteTemplate(template.id);
      await _loadTemplates();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${template.name} deleted')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete template: $error')),
      );
    }
  }

  void _showComingSoon(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _openPreviousScreen() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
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
            onPressed: () {
              _showComingSoon('Settings are coming soon!');
            },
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
            // PAGE HEADING
            Text(
              'Templates',
              style: TextStyle(
                fontFamily: 'GochiHand',
                fontSize: 34,
                color: theme.colorScheme.onSurface,
              ),
            ),

            const SizedBox(height: 4),

            Text(
              'Your reusable checklists for every school day.',
              style: TextStyle(fontSize: 14, color: secondary),
            ),

            const SizedBox(height: 22),

            // CREATE TEMPLATE BUTTON
            FilledButton.icon(
              onPressed: _createTemplate,
              icon: const Icon(Icons.add),
              label: const Text(
                'Create Template',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
                shape: const StadiumBorder(),
              ),
            ),

            const SizedBox(height: 24),

            // SECTION HEADING
            Row(
              children: [
                Expanded(
                  child: Text(
                    'My Saved Templates',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  '${_templates.length} templates',
                  style: TextStyle(color: secondary, fontSize: 12),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // TEMPLATE CARDS
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 38,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Could not load your templates.',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _loadTemplates,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              )
            else if (_templates.isEmpty)
              Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'No templates yet. Tap Create Template to add one.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: secondary),
                  ),
                ),
              )
            else
              for (final template in _templates)
                _buildTemplateCard(theme: theme, template: template),

            const SizedBox(height: 12),

            // INFORMATION TIP
            Card(
              elevation: 0,
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.lightbulb_outline,
                      color: theme.colorScheme.onSecondaryContainer,
                      size: 25,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quick tip',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Apply a saved template to any weekday '
                            'from My Lists. You can merge it with '
                            'existing items or replace the list.',
                            style: TextStyle(
                              height: 1.4,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),

      // BOTTOM NAVIGATION
      bottomNavigationBar: NavigationBar(
        selectedIndex: 2,
        onDestinationSelected: (index) {
          if (index == 0) {
            _openPreviousScreen();
          } else if (index == 1) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const ListsScreen()),
            );
          } else if (index == 3) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const StatisticsScreen()),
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

  // TEMPLATE CARD
  Widget _buildTemplateCard({
    required ThemeData theme,
    required Template template,
  }) {
    final accent = _accent(theme);
    final secondary = _secondaryText(theme);

    final previewItems = template.items.map((item) => item.name).toList();

    final previewText = previewItems.take(3).join(', ');
    final remainingCount = previewItems.length - 3;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _reviewTemplate(template),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // TEMPLATE NAME AND ITEM COUNT
              Row(
                children: [
                  Container(
                    height: 44,
                    width: 44,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      Icons.layers_outlined,
                      color: theme.colorScheme.onPrimaryContainer,
                      size: 25,
                    ),
                  ),

                  const SizedBox(width: 12),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          template.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${template.itemCount} items',
                          style: TextStyle(color: secondary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),

                  Icon(Icons.chevron_right, color: secondary, size: 27),
                ],
              ),

              const SizedBox(height: 14),

              Divider(
                height: 1,
                color: theme.colorScheme.outline.withValues(alpha: 0.25),
              ),

              const SizedBox(height: 12),

              // CONTENT PREVIEW
              Text(
                'PREVIEW',
                style: TextStyle(
                  color: accent,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),

              const SizedBox(height: 6),

              Text(
                previewText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.colorScheme.onSurface,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),

              if (remainingCount > 0) ...[
                const SizedBox(height: 5),
                Text(
                  '+ $remainingCount more items',
                  style: TextStyle(
                    color: secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],

              const SizedBox(height: 12),

              Row(
                children: [
                  Icon(Icons.visibility_outlined, size: 16, color: accent),
                  const SizedBox(width: 6),
                  Text(
                    'Tap to view template',
                    style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
