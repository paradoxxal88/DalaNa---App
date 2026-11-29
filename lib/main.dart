
import 'package:flutter/material.dart';

import 'auth/welcome_screen.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const DalaNaApp());
}

class DalaNaApp extends StatelessWidget {
  const DalaNaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,

      // Light theme is the default.
      theme: AppTheme.light,

      // Keep dark theme available for future theme switching.
      darkTheme: AppTheme.dark,

      // Always use light mode for now.
      themeMode: ThemeMode.light,

      home: const WelcomeScreen(),
    );
  }
}
