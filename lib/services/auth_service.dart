import 'package:firebase_auth/firebase_auth.dart';

/// Guest sign-in scaffold. Firebase Anonymous Authentication must be enabled
/// in Firebase Console before using this method in production.
class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Future<UserCredential> continueAsGuest() {
    return _auth.signInAnonymously();
  }

  Future<void> signOut() => _auth.signOut();
}
