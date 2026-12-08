import 'package:dalana_app/auth/login_screen.dart';
import 'package:dalana_app/screen/home_screen.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

Future<void> _pumpLoginScreen(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
  await tester.pump();
}

Future<void> _pumpLoginForHomeNavigation(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pump();
}

Future<void> _enterValidLoginCredentials(WidgetTester tester) async {
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Enter your email'),
    'student@example.com',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Enter your password'),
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
    'shows unavailable message when Firebase is unavailable during sign in',
    (WidgetTester tester) async {
      await _pumpLoginScreen(tester);
      await _enterValidLoginCredentials(tester);

      await _tapVisible(tester, find.widgetWithText(ElevatedButton, 'Sign In'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(
        find.text('Authentication is currently unavailable. Please try again later.'),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Sign In'), findsOneWidget);
      expect(find.byType(LoginScreen), findsOneWidget);
    },
  );

  testWidgets('validates empty and invalid login fields before auth attempt', (
    WidgetTester tester,
  ) async {
    await _pumpLoginScreen(tester);

    await _tapVisible(tester, find.widgetWithText(ElevatedButton, 'Sign In'));

    expect(tester.takeException(), isNull);
    expect(find.text('Please enter your email address.'), findsOneWidget);
    expect(find.text('Please enter your password.'), findsOneWidget);
    expect(
      find.text('Authentication is currently unavailable. Please try again later.'),
      findsNothing,
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your email'),
      'not-an-email',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your password'),
      'password123',
    );

    await _tapVisible(tester, find.widgetWithText(ElevatedButton, 'Sign In'));

    expect(find.text('Please enter a valid email address.'), findsOneWidget);
    expect(
      find.text('Authentication is currently unavailable. Please try again later.'),
      findsNothing,
    );
  });

  testWidgets('Continue as Guest navigates to HomeScreen without Firebase', (
    WidgetTester tester,
  ) async {
    await _pumpLoginForHomeNavigation(tester);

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
    expect(find.byType(LoginScreen), findsNothing);
  });
}
