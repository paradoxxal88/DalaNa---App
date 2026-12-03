
import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import 'create_template.dart';

class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({super.key});

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  static const List<String> _categories = [
    'Books',
    'Papers',
    'Equipment',
  ];

  // Temporary sample templates.
  // These will eventually come from the shared local database.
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

  int _itemCount(String templateName) {
    return _templates[templateName]!.values.fold<int>(
      0,
      (total, items) => total + items.length,
    );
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

  // CREATE TEMPLATE
  Future<void> _createTemplate() async {
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (context) => const CreateTemplateScreen(),
      ),
    );

    if (!mounted || result == null) return;

    final templateName = result['name'] as String;
    final rawItems = result['items'] as Map<String, dynamic>;

    if (_templates.containsKey(templateName)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A template with this name already exists.'),
        ),
      );
      return;
    }

    setState(() {
      _templates[templateName] = {
        for (final category in _categories)
          category: List<String>.from(rawItems[category] as List),
      };
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$templateName was saved successfully!'),
      ),
    );
  }

  // REVIEW TEMPLATE
  Future<void> _reviewTemplate(String templateName) async {
    final template = _templates[templateName]!;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final secondary = _secondaryText(theme);

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    templateName,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_itemCount(templateName)} items in this template',
                    style: TextStyle(
                      color: secondary,
                    ),
                  ),
                  const SizedBox(height: 20),

                  for (final category in _categories) ...[
                    Row(
                      children: [
                        Icon(
                          _categoryIcon(category),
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
                          '${template[category]!.length}',
                          style: TextStyle(
                            color: secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),

                    if (template[category]!.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 34,
                          bottom: 12,
                        ),
                        child: Text(
                          'No items',
                          style: TextStyle(color: secondary),
                        ),
                      )
                    else
                      ...template[category]!.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(
                            left: 34,
                            bottom: 9,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.circle,
                                size: 7,
                                color: secondary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(item),
                              ),
                            ],
                          ),
                        ),
                      ),

                    const SizedBox(height: 14),
                  ],

                  const SizedBox(height: 8),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        _showComingSoon(
                          'Template editing will be available '
                          'in the Create Template screen.',
                        );
                      },
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit Template'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showComingSoon(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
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
          style: TextStyle(
            fontFamily: 'GochiHand',
            fontSize: 27,
          ),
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
              style: TextStyle(
                fontSize: 14,
                color: secondary,
              ),
            ),

            const SizedBox(height: 22),

            // CREATE TEMPLATE BUTTON
            FilledButton.icon(
              onPressed: _createTemplate,
              icon: const Icon(Icons.add),
              label: const Text(
                'Create Template',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                ),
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
                  style: TextStyle(
                    color: secondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // TEMPLATE CARDS
            for (final templateName in _templates.keys)
              _buildTemplateCard(
                theme: theme,
                templateName: templateName,
              ),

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
          if (index == 0 || index == 1) {
            _openPreviousScreen();
          } else if (index == 3) {
            _showComingSoon('Statistics screen is coming soon!');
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
    required String templateName,
  }) {
    final template = _templates[templateName]!;
    final accent = _accent(theme);
    final secondary = _secondaryText(theme);

    final previewItems = template.values
        .expand((items) => items)
        .toList();

    final previewText = previewItems.take(3).join(', ');
    final remainingCount = previewItems.length - 3;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _reviewTemplate(templateName),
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
                          templateName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${_itemCount(templateName)} items',
                          style: TextStyle(
                            color: secondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),

                  Icon(
                    Icons.chevron_right,
                    color: secondary,
                    size: 27,
                  ),
                ],
              ),

              const SizedBox(height: 14),

              Divider(
                height: 1,
                color: theme.colorScheme.outline
                    .withValues(alpha: 0.25),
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
                  Icon(
                    Icons.visibility_outlined,
                    size: 16,
                    color: accent,
                  ),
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
