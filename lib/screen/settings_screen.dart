import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'reminder_settings_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Color get _accent => AppColors.lightDarkPrimaryBlue;

  Color get _secondaryText => AppColors.lightSecondaryText;

  void _showComingSoon(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            _sectionLabel('ACCOUNT'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.cloud_outlined, color: _accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Sign in to back up your lists',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Cloud backup is coming soon. You will eventually be able '
                      'to back up your lists and access them across devices.',
                      style: TextStyle(color: _secondaryText, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () =>
                          _showComingSoon(context, 'Cloud backup coming soon'),
                      icon: const Icon(Icons.login),
                      label: const Text('Sign In'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.lightPrimaryBlue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            _sectionLabel('PREFERENCES'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.alarm_outlined, color: _accent),
                    title: const Text('Reminder Settings'),
                    subtitle: const Text(
                      'Choose when and how you are reminded.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ReminderSettingsScreen(),
                        ),
                      );
                    },
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.dividerColor.withValues(alpha: 0.7),
                  ),
                  ListTile(
                    leading: Icon(Icons.notifications_none, color: _accent),
                    title: const Text('Notifications & Widget'),
                    subtitle: const Text(
                      'Notification controls and the home-screen widget.',
                    ),
                    trailing: Text(
                      'Coming soon',
                      style: TextStyle(color: _secondaryText, fontSize: 12),
                    ),
                    onTap: () => _showComingSoon(
                      context,
                      'Notifications & Widget coming soon',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: _secondaryText,
        ),
      ),
    );
  }
}
