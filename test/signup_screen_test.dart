import 'package:dalana_app/auth/signup_screen.dart';
import 'package:dalana_app/screen/home_screen.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

Future<void> _pumpSignupScreen(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: SignupScreen()));
  await tester.pump();
}

Future<void> _pumpSignupForHomeNavigation(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(const MaterialApp(home: SignupScreen()));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pump();
}

Future<void> _enterValidSignupFields(WidgetTester tester) async {
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Enter your email'),
    'student@example.com',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Create a password'),
    'password123',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Re-enter your password'),
    'password123',
  );
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(initTestDatabase);

  tearDown(() async {
    await DatabaseService.instance.resetForTesting();
  });

  testWidgets(
    'shows unavailable message when Firebase is unavailable during account creation',
    (WidgetTester tester) async {
      await _pumpSignupScreen(tester);
      await _enterValidSignupFields(tester);

      await _tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Create Account'),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(
        find.text('Authentication is currently unavailable. Please try again later.'),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.widgetWithText(ElevatedButton, 'Create Account'),
        findsOneWidget,
      );
      expect(find.byType(SignupScreen), findsOneWidget);
    },
  );

  testWidgets(
    'validates invalid input and mismatched passwords before auth attempt',
    (WidgetTester tester) async {
      await _pumpSignupScreen(tester);

      await _tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Create Account'),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Please enter your email address.'), findsOneWidget);
      expect(find.text('Please create a password.'), findsOneWidget);
      expect(find.text('Please confirm your password.'), findsOneWidget);
      expect(
        find.text('Authentication is currently unavailable. Please try again later.'),
        findsNothing,
      );

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your email'),
        'not-an-email',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Create a password'),
        '12345',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Re-enter your password'),
        'different123',
      );

      await _tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Create Account'),
      );

      expect(find.text('Please enter a valid email address.'), findsOneWidget);
      expect(
        find.text('Password must be at least 6 characters.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Create a password'),
        'password123',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Re-enter your password'),
        'different123',
      );
      await _tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Create Account'),
      );

      expect(find.text('Passwords do not match.'), findsOneWidget);
      expect(
        find.text('Authentication is currently unavailable. Please try again later.'),
        findsNothing,
      );
    },
  );

  testWidgets('Continue as Guest navigates to HomeScreen without Firebase', (
    WidgetTester tester,
  ) async {
    await _pumpSignupForHomeNavigation(tester);

    await tester.runAsync(() async {
      final guestButton = find.text('Continue as Guest');
      await tester.ensureVisible(guestButton);
      await tester.pump();
      await tester.tap(guestButton);
      await tester.pump();
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(SignupScreen), findsNothing);
  });
}
