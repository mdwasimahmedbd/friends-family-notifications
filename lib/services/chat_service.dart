import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'notification_service.dart';

class ChatService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String get currentUid {
    final uid = _auth.currentUser?.uid;
    if (uid == null) {
      throw StateError('User is not authenticated.');
    }
    return uid;
  }

  String privateChatId(String otherUid) {
    if (otherUid.isEmpty || otherUid == currentUid) {
      throw ArgumentError('Invalid chat participant.');
    }

    final members = [currentUid, otherUid]..sort();
    return '${members[0]}_${members[1]}';
  }

  Future<String> openPrivateChat(String otherUid) async {
    final chatId = privateChatId(otherUid);
    final chatRef = _db.collection('chats').doc(chatId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(chatRef);

      if (!snapshot.exists) {
        final members = [currentUid, otherUid]..sort();
        final now = FieldValue.serverTimestamp();

        transaction.set(chatRef, {
          'type': 'private',
          'memberIds': members,
          'createdAt': now,
          'updatedAt': now,
        });
      }
    });

    return chatId;
  }

  // Create a group. The creator becomes its owner and first admin.
  Future<String> createGroup({
    required String name,
    String description = '',
    required List<String> memberIds,
  }) async {
    final cleanName = name.trim();
    final cleanDescription = description.trim();

    if (cleanName.isEmpty || cleanName.length > 60) {
      throw ArgumentError('Group name must be 1–60 characters.');
    }

    if (cleanDescription.length > 300) {
      throw ArgumentError('Description cannot exceed 300 characters.');
    }

    final members = <String>{currentUid, ...memberIds};

    if (members.length < 2 || members.length > 500) {
      throw ArgumentError('A group must have 2–500 members.');
    }

    if (members.contains('')) {
      throw ArgumentError('Invalid member ID.');
    }

    // Confirm that every selected account exists.
    for (final uid in members) {
      final user = await _db.collection('users').doc(uid).get();
      if (!user.exists) {
        throw StateError('A selected user does not exist: $uid');
      }
    }

    final groupRef = _db.collection('chats').doc();

    await groupRef.set({
      'type': 'group',
      'name': cleanName,
      'description': cleanDescription,
      'ownerId': currentUid,
      'adminIds': [currentUid],
      'memberIds': members.toList(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return groupRef.id;
  }

  // Any group member may add another existing user.
  Future<void> addGroupMember({
    required String chatId,
    required String userId,
  }) async {
    if (userId.isEmpty || userId == currentUid) {
      throw ArgumentError('Invalid member ID.');
    }

    final user = await _db.collection('users').doc(userId).get();
    if (!user.exists) {
      throw StateError('User does not exist.');
    }

    final ref = _db.collection('chats').doc(chatId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);

      if (!snapshot.exists) {
        throw StateError('Group does not exist.');
      }

      final data = snapshot.data()!;
      if (data['type'] != 'group') {
        throw StateError('This is not a group.');
      }

      final members = List<String>.from(data['memberIds'] ?? []);

      if (!members.contains(currentUid)) {
        throw StateError('Only group members can add users.');
      }

      if (members.contains(userId)) return;
      if (members.length >= 500) {
        throw StateError('Group member limit reached.');
      }

      transaction.update(ref, {
        'memberIds': FieldValue.arrayUnion([userId]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // Only the owner or an admin can remove a member.
  // Only the owner can remove an admin.
  Future<void> removeGroupMember({
    required String chatId,
    required String userId,
  }) async {
    final ref = _db.collection('chats').doc(chatId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);

      if (!snapshot.exists) {
        throw StateError('Group does not exist.');
      }

      final data = snapshot.data()!;
      if (data['type'] != 'group') {
        throw StateError('This is not a group.');
      }

      final ownerId = data['ownerId'] as String;
      final admins = List<String>.from(data['adminIds'] ?? []);
      final members = List<String>.from(data['memberIds'] ?? []);

      if (currentUid != ownerId && !admins.contains(currentUid)) {
        throw StateError('Only admins can remove members.');
      }

      if (userId == ownerId) {
        throw StateError('The group owner cannot be removed.');
      }

      if (admins.contains(userId) && currentUid != ownerId) {
        throw StateError('Only the owner can remove an admin.');
      }

      if (!members.contains(userId)) return;

      final updatedMembers = [...members]..remove(userId);
      final updatedAdmins = [...admins]..remove(userId);

      transaction.update(ref, {
        'memberIds': updatedMembers,
        'adminIds': updatedAdmins,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // Only the owner can promote a member to admin.
  Future<void> promoteToAdmin({
    required String chatId,
    required String userId,
  }) async {
    final ref = _db.collection('chats').doc(chatId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);

      if (!snapshot.exists) {
        throw StateError('Group does not exist.');
      }

      final data = snapshot.data()!;

      if (data['type'] != 'group' || data['ownerId'] != currentUid) {
        throw StateError('Only the owner can appoint admins.');
      }

      final members = List<String>.from(data['memberIds'] ?? []);
      final admins = List<String>.from(data['adminIds'] ?? []);

      if (!members.contains(userId)) {
        throw StateError('User is not a group member.');
      }

      if (admins.contains(userId)) return;
      if (admins.length >= 50) {
        throw StateError('Admin limit reached.');
      }

      transaction.update(ref, {
        'adminIds': FieldValue.arrayUnion([userId]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // Only the owner can remove an admin role.
  Future<void> removeAdmin({
    required String chatId,
    required String userId,
  }) async {
    final ref = _db.collection('chats').doc(chatId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);

      if (!snapshot.exists) {
        throw StateError('Group does not exist.');
      }

      final data = snapshot.data()!;

      if (data['type'] != 'group' || data['ownerId'] != currentUid) {
        throw StateError('Only the owner can remove admins.');
      }

      if (userId == currentUid) {
        throw StateError('The owner cannot remove their own admin role.');
      }

      final admins = List<String>.from(data['adminIds'] ?? []);

      transaction.update(ref, {
        'adminIds': admins.where((id) => id != userId).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // Owner and admins can update group information.
  Future<void> updateGroupInfo({
    required String chatId,
    required String name,
    required String description,
  }) async {
    final cleanName = name.trim();
    final cleanDescription = description.trim();

    if (cleanName.isEmpty || cleanName.length > 60) {
      throw ArgumentError('Group name must be 1–60 characters.');
    }

    if (cleanDescription.length > 300) {
      throw ArgumentError('Description cannot exceed 300 characters.');
    }

    final ref = _db.collection('chats').doc(chatId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);

      if (!snapshot.exists) {
        throw StateError('Group does not exist.');
      }

      final data = snapshot.data()!;
      final admins = List<String>.from(data['adminIds'] ?? []);

      if (data['type'] != 'group' ||
          (data['ownerId'] != currentUid && !admins.contains(currentUid))) {
        throw StateError('Only admins can edit group information.');
      }

      transaction.update(ref, {
        'name': cleanName,
        'description': cleanDescription,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // A normal member can leave. The owner must transfer ownership first.
  Future<void> leaveGroup(String chatId) async {
    final ref = _db.collection('chats').doc(chatId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);

      if (!snapshot.exists) {
        throw StateError('Group does not exist.');
      }

      final data = snapshot.data()!;

      if (data['type'] != 'group') {
        throw StateError('This is not a group.');
      }

      if (data['ownerId'] == currentUid) {
        throw StateError('The owner must transfer ownership before leaving.');
      }

      final members = List<String>.from(data['memberIds'] ?? []);
      final admins = List<String>.from(data['adminIds'] ?? []);

      members.remove(currentUid);
      admins.remove(currentUid);

      transaction.update(ref, {
        'memberIds': members,
        'adminIds': admins,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> myChats() {
    return _db
        .collection('chats')
        .where('memberIds', arrayContains: currentUid)
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> messages(String chatId) {
    return _db
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  Future<void> sendText({
    required String chatId,
    required String text,
  }) async {
    final clean = text.trim();

    if (clean.isEmpty) return;
    if (clean.length > 4000) {
      throw ArgumentError('Message cannot exceed 4000 characters.');
    }

    final chatRef = _db.collection('chats').doc(chatId);
    final messageRef = chatRef.collection('messages').doc();

    await _db.runTransaction((transaction) async {
      final chatSnapshot = await transaction.get(chatRef);

      if (!chatSnapshot.exists) {
        throw StateError('Chat does not exist.');
      }

      final data = chatSnapshot.data()!;
      final members = List<String>.from(data['memberIds'] ?? []);

      if (!members.contains(currentUid)) {
        throw StateError('You are not a member of this chat.');
      }

      final now = FieldValue.serverTimestamp();

      transaction.set(messageRef, {
        'senderId': currentUid,
        'type': 'text',
        'text': clean,
        'createdAt': now,
      });

      transaction.update(chatRef, {
        'lastMessage': clean,
        'lastMessageAt': now,
        'lastSenderId': currentUid,
        'updatedAt': now,
      });
    });

    await NotificationService.instance.notifyMessage(
      chatId: chatId,
      messageId: messageRef.id,
    );
  }
}
