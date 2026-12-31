import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_user.dart';

class ProfileService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Guest authentication is not available.');
    }
    return user.uid;
  }

  DocumentReference<Map<String, dynamic>> get _profileRef =>
      _db.collection('users').doc(_uid);

  Future<void> ensureProfileExists() async {
    final snapshot = await _profileRef.get();

    if (!snapshot.exists) {
      await _profileRef.set({
        'uid': _uid,
        'username': '',
        'displayName': 'Friend',
        'notificationsEnabled': false,
        'photoUrl': null,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Stream<AppUser?> profileStream() {
    return _profileRef.snapshots().map((snapshot) {
      if (!snapshot.exists) return null;
      return AppUser.fromMap(snapshot.data()!);
    });
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    await _profileRef.set({
      'notificationsEnabled': enabled,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> updateHomeNote(String note) async {
    final cleanNote = note.trim();

    if (cleanNote.isEmpty) {
      throw ArgumentError('Home note cannot be empty.');
    }
    if (cleanNote.length > 200) {
      throw ArgumentError('Home note cannot exceed 200 characters.');
    }

    await _profileRef.update({
      'homeNote': cleanNote,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateProfile({
    required String displayName,
    String? username,
    String? photoUrl,
  }) async {
    final cleanName = displayName.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Display name cannot be empty.');
    }

    final updates = <String, dynamic>{
      'displayName': cleanName,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (username != null) {
      updates['username'] = username.trim();
    }
    if (photoUrl != null) {
      updates['photoUrl'] = photoUrl;
    }

    await _profileRef.update(updates);
  }
}
