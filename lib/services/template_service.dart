
class TemplateService {
  TemplateService._();

  static const List<String> categories = [
    'Books',
    'Papers',
    'Equipment',
  ];

  // Shared temporary template collection.
  static final Map<String, Map<String, List<String>>> _templates = {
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

  // Both screens access the same templates.
  static Map<String, Map<String, List<String>>> get templates =>
      _templates;

  static int itemCount(String templateName) {
    final template = _templates[templateName];
    if (template == null) return 0;

    return template.values.fold<int>(
      0,
      (total, items) => total + items.length,
    );
  }

  // Save a newly created template.
  static bool addTemplate(
    String name,
    Map<String, List<String>> items,
  ) {
    final trimmedName = name.trim();

    if (trimmedName.isEmpty ||
        _templates.containsKey(trimmedName)) {
      return false;
    }

    _templates[trimmedName] = {
      for (final category in categories)
        category: List<String>.from(items[category] ?? []),
    };

    return true;
  }

  // Retrieve a copy of a template.
  static Map<String, List<String>>? getTemplate(String name) {
    final template = _templates[name];
    if (template == null) return null;

    return {
      for (final category in categories)
        category: List<String>.from(template[category] ?? []),
    };
  }
}
