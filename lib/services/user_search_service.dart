import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_user.dart';

class UserSearchService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<List<AppUser>> searchUsers(String query) async {
    final value = query.trim();

    if (value.isEmpty) return [];

    final currentUid = _auth.currentUser?.uid;
    final results = <String, AppUser>{};

    // Search by exact permanent Firebase UID.
    final uidSnapshot =
        await _db.collection('users').doc(value).get();

    if (uidSnapshot.exists && uidSnapshot.data() != null) {
      final user = AppUser.fromMap(uidSnapshot.data()!);
      if (user.uid != currentUid) {
        results[user.uid] = user;
      }
    }

    // Search all users with the exact same display name.
    final nameSnapshot = await _db
        .collection('users')
        .where('displayName', isEqualTo: value)
        .limit(50)
        .get();

    for (final document in nameSnapshot.docs) {
      final user = AppUser.fromMap(document.data());

      if (user.uid != currentUid) {
        results[user.uid] = user;
      }
    }

    return results.values.toList();
  }
}
