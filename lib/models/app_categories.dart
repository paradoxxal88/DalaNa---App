import 'package:flutter/material.dart';

abstract final class AppCategories {
  static const List<String> defaultNames = ['Books', 'Papers', 'Equipment'];

  static IconData iconFor(String category) {
    switch (category.trim().toLowerCase()) {
      case 'books':
        return Icons.menu_book_outlined;
      case 'papers':
        return Icons.description_outlined;
      case 'equipment':
        return Icons.medical_services_outlined;
      default:
        return Icons.label_outline;
    }
  }
}
