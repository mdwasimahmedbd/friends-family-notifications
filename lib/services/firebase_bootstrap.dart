import 'package:firebase_core/firebase_core.dart';

/// Firebase initialization.
/// Run `flutterfire configure` after creating your Firebase project.
/// It generates lib/firebase_options.dart. Then replace this file with
/// the generated DefaultFirebaseOptions configuration as described in README.
class FirebaseBootstrap {
  static Future<void> initialize() async {
    try {
      await Firebase.initializeApp();
    } catch (_) {
      // The UI prototype remains usable until Firebase is configured.
      // Production builds must configure Firebase and handle initialization errors.
    }
  }
}
