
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
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      home: const WelcomeScreen(),
    );
  }
}
