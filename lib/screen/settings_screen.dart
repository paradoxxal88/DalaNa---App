import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../auth/login_screen.dart';
import '../auth/welcome_screen.dart';
import '../services/firebase_service.dart';
import '../theme/app_colors.dart';
import 'reminder_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  FirebaseService? _firebaseService;
  late final Stream<User?> _authStateChanges;
  bool _isLoggingOut = false;

  @override
  void initState() {
    super.initState();
    try {
      _firebaseService = FirebaseService();
      _authStateChanges = _firebaseService!.authStateChanges();
    } catch (_) {
      _authStateChanges = Stream<User?>.value(null);
    }
  }

  Color get _accent => AppColors.lightDarkPrimaryBlue;

  Color get _secondaryText => AppColors.lightSecondaryText;

  void _showComingSoon(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _logout() async {
    if (_isLoggingOut || _firebaseService == null) return;

    setState(() {
      _isLoggingOut = true;
    });

    try {
      await _firebaseService!.signOut();

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const WelcomeScreen()),
        (route) => false,
      );
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Could not log out. Please try again.'),
          ),
        );
    } finally {
      if (mounted) {
        setState(() {
          _isLoggingOut = false;
        });
      }
    }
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
                child: StreamBuilder<User?>(
                  stream: _authStateChanges,
                  builder: (context, snapshot) {
                    final user = snapshot.data;
                    final isSignedIn = user != null;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isSignedIn
                                  ? Icons.account_circle_outlined
                                  : Icons.cloud_outlined,
                              color: _accent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                isSignedIn
                                    ? (user.email ?? 'Signed in account')
                                    : 'Sign in to back up your lists',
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
                          isSignedIn
                              ? 'Cloud backup and synchronization are not yet available. Your lists remain stored locally on this device.'
                              : 'Cloud backup is coming soon. You will eventually be able to back up your lists and access them across devices.',
                          style: TextStyle(color: _secondaryText, fontSize: 13),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _isLoggingOut
                              ? null
                              : () {
                                  if (isSignedIn) {
                                    _logout();
                                  } else {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => const LoginScreen(),
                                      ),
                                    );
                                  }
                                },
                          icon: _isLoggingOut
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(isSignedIn ? Icons.logout : Icons.login),
                          label: Text(isSignedIn ? 'Log Out' : 'Sign In'),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.lightPrimaryBlue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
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
                    leading: Icon(Icons.widgets_outlined, color: _accent),
                    title: const Text('Home-Screen Widget'),
                    subtitle: const Text(
                      "Add the DalaNa widget to your Android home screen to see tomorrow's checklist and remaining items.",
                    ),
                    onTap: () => _showComingSoon(
                      context,
                      "Add the DalaNa widget from your Android home screen's widget picker.",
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
