import 'dart:async';

import 'package:dalana_app/services/firebase_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeUser extends Fake implements User {
  _FakeUser({this.email = 'student@example.com', this.uid = 'uid-1'});

  @override
  final String? email;

  @override
  final String uid;
}

class _FakeUserCredential extends Fake implements UserCredential {
  _FakeUserCredential({this.user});

  @override
  final User? user;
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  _FakeUser? currentUserValue;
  Stream<User?> authStateChangesValue = const Stream<User?>.empty();

  String? createEmail;
  String? createPassword;
  Future<UserCredential> Function({
    required String email,
    required String password,
  })? createHandler;

  String? signInEmail;
  String? signInPassword;
  Future<UserCredential> Function({
    required String email,
    required String password,
  })? signInHandler;

  int signOutCallCount = 0;
  Future<void> Function()? signOutHandler;

  @override
  User? get currentUser => currentUserValue;

  @override
  Stream<User?> authStateChanges() => authStateChangesValue;

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) {
    createEmail = email;
    createPassword = password;
    final handler = createHandler;
    if (handler == null) {
      throw UnimplementedError('createHandler not set');
    }
    return handler(email: email, password: password);
  }

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) {
    signInEmail = email;
    signInPassword = password;
    final handler = signInHandler;
    if (handler == null) {
      throw UnimplementedError('signInHandler not set');
    }
    return handler(email: email, password: password);
  }

  @override
  Future<void> signOut() {
    signOutCallCount++;
    final handler = signOutHandler;
    if (handler != null) {
      return handler();
    }
    return Future<void>.value();
  }
}

void main() {
  group('FirebaseService', () {
    test('currentUser returns injected user unchanged', () {
      final fakeAuth = _FakeFirebaseAuth();
      final user = _FakeUser(email: 'user@example.com', uid: 'uid-123');
      fakeAuth.currentUserValue = user;
      final service = FirebaseService(auth: fakeAuth);

      expect(service.currentUser, same(user));
      expect(service.currentUser?.email, 'user@example.com');
    });

    test('currentUser returns null when no user is signed in', () {
      final fakeAuth = _FakeFirebaseAuth()..currentUserValue = null;
      final service = FirebaseService(auth: fakeAuth);

      expect(service.currentUser, isNull);
    });

    test(
      'authStateChanges returns injected stream and emits signed-out/signed-in states',
      () async {
        final fakeAuth = _FakeFirebaseAuth();
        final signedInUser = _FakeUser(email: 'signedin@example.com');
        final controller = StreamController<User?>();
        final injectedStream = controller.stream;
        fakeAuth.authStateChangesValue = injectedStream;
        final service = FirebaseService(auth: fakeAuth);

        expect(service.authStateChanges(), same(injectedStream));

        final events = <User?>[];
        final subscription = service.authStateChanges().listen(events.add);

        controller.add(null);
        controller.add(signedInUser);
        await Future<void>.delayed(Duration.zero);
        await controller.close();
        await subscription.cancel();

        expect(events, hasLength(2));
        expect(events[0], isNull);
        expect(events[1], same(signedInUser));
      },
    );

    test('createAccountWithEmail forwards credentials and returns credential', () async {
      final fakeAuth = _FakeFirebaseAuth();
      final expectedCredential = _FakeUserCredential(
        user: _FakeUser(email: 'new@example.com'),
      );
      fakeAuth.createHandler = ({required String email, required String password}) async {
        return expectedCredential;
      };
      final service = FirebaseService(auth: fakeAuth);

      final result = await service.createAccountWithEmail(
        email: 'new@example.com',
        password: 'secret123',
      );

      expect(fakeAuth.createEmail, 'new@example.com');
      expect(fakeAuth.createPassword, 'secret123');
      expect(result, same(expectedCredential));
    });

    test('createAccountWithEmail propagates FirebaseAuthException', () async {
      final fakeAuth = _FakeFirebaseAuth();
      fakeAuth.createHandler = ({required String email, required String password}) async {
        throw FirebaseAuthException(code: 'email-already-in-use');
      };
      final service = FirebaseService(auth: fakeAuth);

      await expectLater(
        () => service.createAccountWithEmail(
          email: 'new@example.com',
          password: 'secret123',
        ),
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.code,
            'code',
            'email-already-in-use',
          ),
        ),
      );
    });

    test('signInWithEmail forwards credentials and returns credential', () async {
      final fakeAuth = _FakeFirebaseAuth();
      final expectedCredential = _FakeUserCredential(
        user: _FakeUser(email: 'known@example.com'),
      );
      fakeAuth.signInHandler = ({required String email, required String password}) async {
        return expectedCredential;
      };
      final service = FirebaseService(auth: fakeAuth);

      final result = await service.signInWithEmail(
        email: 'known@example.com',
        password: 'password123',
      );

      expect(fakeAuth.signInEmail, 'known@example.com');
      expect(fakeAuth.signInPassword, 'password123');
      expect(result, same(expectedCredential));
    });

    test('signInWithEmail propagates FirebaseAuthException', () async {
      final fakeAuth = _FakeFirebaseAuth();
      fakeAuth.signInHandler = ({required String email, required String password}) async {
        throw FirebaseAuthException(code: 'wrong-password');
      };
      final service = FirebaseService(auth: fakeAuth);

      await expectLater(
        () => service.signInWithEmail(
          email: 'known@example.com',
          password: 'wrong-password',
        ),
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.code,
            'code',
            'wrong-password',
          ),
        ),
      );
    });

    test('signOut calls underlying auth signOut', () async {
      final fakeAuth = _FakeFirebaseAuth();
      var completed = false;
      fakeAuth.signOutHandler = () async {
        completed = true;
      };
      final service = FirebaseService(auth: fakeAuth);

      await service.signOut();

      expect(fakeAuth.signOutCallCount, 1);
      expect(completed, isTrue);
    });

    test('signOut propagates errors', () async {
      final fakeAuth = _FakeFirebaseAuth();
      fakeAuth.signOutHandler = () async {
        throw FirebaseAuthException(code: 'network-request-failed');
      };
      final service = FirebaseService(auth: fakeAuth);

      await expectLater(
        service.signOut,
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.code,
            'code',
            'network-request-failed',
          ),
        ),
      );
      expect(fakeAuth.signOutCallCount, 1);
    });
  });
}
