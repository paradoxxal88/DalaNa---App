import 'package:dalana_app/auth/login_screen.dart';
import 'package:dalana_app/auth/signup_screen.dart';
import 'package:dalana_app/screen/home_screen.dart';
import 'package:dalana_app/services/firebase_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

class _FakeUserCredential extends Fake implements UserCredential {}

class _FakeFirebaseService extends FirebaseService {
  _FakeFirebaseService() : super(auth: null);

  @override
  User? get currentUser => null;

  @override
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) async {
    return _FakeUserCredential();
  }

  @override
  Future<UserCredential> createAccountWithEmail({
    required String email,
    required String password,
  }) async {
    return _FakeUserCredential();
  }
}

void main() {
  group('Post-auth backup prompt integration', () {
    setUp(initTestDatabase);

    testWidgets('successful login invokes post-auth backup flow before Home', (tester) async {
      final calls = <int>[0];
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: LoginScreen(
            firebaseService: _FakeFirebaseService(),
            postAuthBackupRunner: (context, {firebaseService, coordinator, uploader, exportService}) async {
              calls[0]++;
            },
          ),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();

      await tester.enterText(find.widgetWithText(TextFormField, 'Enter your email'), 'student@example.com');
      await tester.enterText(find.widgetWithText(TextFormField, 'Enter your password'), 'password123');
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Sign In'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Sign In'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(calls[0], 1);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('successful signup invokes post-auth backup flow before Home', (tester) async {
      final calls = <int>[0];
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: SignupScreen(
            firebaseService: _FakeFirebaseService(),
            postAuthBackupRunner: (context, {firebaseService, coordinator, uploader, exportService}) async {
              calls[0]++;
            },
          ),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();

      await tester.enterText(find.widgetWithText(TextFormField, 'Enter your email'), 'student@example.com');
      await tester.enterText(find.widgetWithText(TextFormField, 'Create a password'), 'password123');
      await tester.enterText(find.widgetWithText(TextFormField, 'Re-enter your password'), 'password123');
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Create Account'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create Account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(calls[0], 1);
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });
}

