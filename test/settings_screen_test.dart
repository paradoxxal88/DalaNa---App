import 'package:dalana_app/screen/reminder_settings_screen.dart';
import 'package:dalana_app/screen/settings_screen.dart';
import 'package:dalana_app/services/reminder_service.dart';
import 'package:dalana_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ReminderService.instance.resetForTesting();
  });

  tearDown(ReminderService.instance.resetForTesting);

  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const SettingsScreen()),
    );
    await tester.pump();
  }

  testWidgets('shows the account and preferences sections', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester);

    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(find.text('Sign in to back up your lists'), findsOneWidget);
    expect(find.text('PREFERENCES'), findsOneWidget);
    expect(find.text('Reminder Settings'), findsOneWidget);
    expect(find.text('Notifications & Widget'), findsOneWidget);
    expect(find.text('Coming soon'), findsOneWidget);
  });

  testWidgets('Sign In reports that cloud backup is coming soon', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Cloud backup coming soon'), findsOneWidget);
  });

  testWidgets('Notifications & Widget reports that it is coming soon', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester);

    await tester.tap(find.text('Notifications & Widget'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Notifications & Widget coming soon'), findsOneWidget);
  });

  testWidgets('Reminder Settings opens the detailed reminder screen', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester);

    await tester.tap(find.text('Reminder Settings'));
    await tester.pumpAndSettle();

    expect(find.byType(ReminderSettingsScreen), findsOneWidget);
    expect(find.text('Enable reminders'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
  });
}
