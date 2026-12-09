import 'package:firebase_auth/firebase_auth.dart';
// ignore_for_file: prefer_initializing_formals

class FirebaseService {
  FirebaseService({FirebaseAuth? auth}) : _auth = auth;

  final FirebaseAuth? _auth;

  FirebaseAuth get _resolvedAuth => _auth ?? FirebaseAuth.instance;

  User? get currentUser => _resolvedAuth.currentUser;

  Stream<User?> authStateChanges() => _resolvedAuth.authStateChanges();

  Future<UserCredential> createAccountWithEmail({
    required String email,
    required String password,
  }) {
    return _resolvedAuth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
  }

  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) {
    return _resolvedAuth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
  }

  Future<void> signOut() {
    return _resolvedAuth.signOut();
  }
}

