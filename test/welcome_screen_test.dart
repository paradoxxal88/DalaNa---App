import 'dart:async';

import 'package:dalana_app/auth/welcome_screen.dart';
import 'package:dalana_app/screen/home_screen.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:dalana_app/services/firebase_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

class _FakeUser extends Fake implements User {}

class _FakeFirebaseService implements FirebaseService {
  _FakeFirebaseService({
    this.currentUserValue,
    this.onSignOut,
  });

  User? currentUserValue;
  final Future<void> Function()? onSignOut;
  int signOutCallCount = 0;
  final List<String> calls = <String>[];

  @override
  User? get currentUser => currentUserValue;

  @override
  Stream<User?> authStateChanges() => Stream<User?>.value(currentUserValue);

  @override
  Future<UserCredential> createAccountWithEmail({
    required String email,
    required String password,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> signOut() async {
    signOutCallCount++;
    calls.add('signOut');
    final handler = onSignOut;
    if (handler != null) {
      await handler();
    }
    currentUserValue = null;
  }
}

Future<void> _pumpWelcome(WidgetTester tester, {FirebaseService? service, FirebaseService Function()? factory}) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(
      MaterialApp(
        home: WelcomeScreen(
          firebaseService: service,
          firebaseServiceFactory: factory,
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pump();
}

Future<void> _tapContinueAsGuest(WidgetTester tester) async {
  final button = find.widgetWithText(ElevatedButton, 'Continue as Guest');
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(initTestDatabase);

  tearDown(() async {
    await DatabaseService.instance.resetForTesting();
  });

  testWidgets('Guest access with no active Firebase session navigates to HomeScreen', (WidgetTester tester) async {
    final service = _FakeFirebaseService(currentUserValue: null);

    await _pumpWelcome(tester, service: service);
    await tester.runAsync(() async {
      await _tapContinueAsGuest(tester);
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(service.signOutCallCount, 0);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(WelcomeScreen), findsNothing);
  });

  testWidgets('Guest access with active session signs out before navigating to HomeScreen', (WidgetTester tester) async {
    final events = <String>[];
    final service = _FakeFirebaseService(
      currentUserValue: _FakeUser(),
      onSignOut: () async {
        events.add('signOut');
      },
    );

    await _pumpWelcome(tester, service: service);
    await tester.runAsync(() async {
      await _tapContinueAsGuest(tester);
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(service.signOutCallCount, 1);
    expect(events, ['signOut']);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(WelcomeScreen), findsNothing);
  });

  testWidgets('Sign-out failure shows error and does not enter Guest Mode', (WidgetTester tester) async {
    final service = _FakeFirebaseService(
      currentUserValue: _FakeUser(),
      onSignOut: () async {
        throw Exception('network');
      },
    );

    await _pumpWelcome(tester, service: service);
    await _tapContinueAsGuest(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(service.signOutCallCount, 1);
    expect(find.text('Could not continue as guest. Please try again.'), findsOneWidget);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });

  testWidgets('Duplicate taps trigger only one sign-out while in progress', (WidgetTester tester) async {
    final completer = Completer<void>();
    final service = _FakeFirebaseService(
      currentUserValue: _FakeUser(),
      onSignOut: () => completer.future,
    );

    await _pumpWelcome(tester, service: service);

    final guestButton = find.byType(ElevatedButton);
    expect(guestButton, findsOneWidget);

    await tester.tap(guestButton);
    await tester.pump();
    await tester.tap(guestButton, warnIfMissed: false);
    await tester.pump();
    await tester.tap(guestButton, warnIfMissed: false);
    await tester.pump();

    expect(service.signOutCallCount, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.runAsync(() async {
      completer.complete();
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(service.signOutCallCount, 1);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('Firebase unavailable fallback preserves guest access without crashing', (WidgetTester tester) async {
    await _pumpWelcome(
      tester,
      factory: () => throw Exception('no firebase'),
    );

    await tester.runAsync(() async {
      await _tapContinueAsGuest(tester);
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(WelcomeScreen), findsNothing);
  });
}
