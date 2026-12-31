import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'screens/app_shell.dart';
import 'services/profile_service.dart';
import 'services/ad_service.dart';
import 'services/notification_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'screens/private_chat_screen.dart';
import 'screens/group_chat_screen.dart';
import 'screens/call_screen.dart';

final GlobalKey<NavigatorState> appNavigatorKey =
    GlobalKey<NavigatorState>();


Future<void> _openNotification(Map<String, dynamic> data) async {
  final navigator = appNavigatorKey.currentState;
  if (navigator == null) return;

  final chatId = data['chatId']?.toString();
  final callId = data['callId']?.toString();

  try {
    if (callId != null && callId.isNotEmpty) {
      final snapshot = await FirebaseFirestore.instance
          .collection('calls')
          .doc(callId)
          .get();
      final call = snapshot.data();
      final uid = FirebaseAuth.instance.currentUser?.uid;

      if (!snapshot.exists ||
          call == null ||
          call['calleeId'] != uid ||
          call['status'] != 'ringing') return;

      final callerId = call['callerId']?.toString() ?? '';
      final profile = await FirebaseFirestore.instance
          .collection('users')
          .doc(callerId)
          .get();
      final name = profile.data()?['displayName']?.toString().trim();

      navigator.push(MaterialPageRoute(
        builder: (_) => CallScreen(
          peerId: callerId,
          peerName: name == null || name.isEmpty ? 'Friend' : name,
          type: call['type'] == 'video' ? 'video' : 'audio',
          incomingCallId: callId,
        ),
      ));
      return;
    }

    if (chatId == null || chatId.isEmpty) return;

    final snapshot = await FirebaseFirestore.instance
        .collection('chats')
        .doc(chatId)
        .get();
    final chat = snapshot.data();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!snapshot.exists || chat == null) return;

    final members = List<String>.from(chat['memberIds'] ?? []);
    if (uid == null || !members.contains(uid)) return;

    if (chat['type'] == 'group') {
      navigator.push(MaterialPageRoute(
        builder: (_) => GroupChatScreen(chatId: chatId),
      ));
    } else {
      final otherUid = members.firstWhere(
        (id) => id != uid,
        orElse: () => '',
      );
      if (otherUid.isEmpty) return;

      final profile = await FirebaseFirestore.instance
          .collection('users')
          .doc(otherUid)
          .get();
      final name = profile.data()?['displayName']?.toString().trim();

      navigator.push(MaterialPageRoute(
        builder: (_) => PrivateChatScreen(
          chatId: chatId,
          otherUid: otherUid,
          otherName: name == null || name.isEmpty ? 'Friend' : name,
        ),
      ));
    }
  } catch (e) {
    debugPrint('Notification navigation failed: $e');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'AIzaSyDxgboFxlapturf2S5apShPUQ4cQKYEzfw',
      appId: '1:665545594415:android:2a49e25bb9958f282f98da',
      messagingSenderId: '665545594415',
      projectId: 'friends-family-27a35',
      storageBucket: 'friends-family-27a35.firebasestorage.app',
    ),
  );

  // Do not initialize FCM until the user enables notifications.
  try {
    await NotificationService.instance.prepareForStartup();
  } catch (e) {
    debugPrint('Could not disable FCM auto-init at startup: $e');
  }

  // Initialize Google Mobile Ads without blocking app startup.
  try {
    await AdService.initialize();
  } catch (e) {
    debugPrint('AdMob initialization failed: $e');
  }

  // Silently create a persistent guest session; no login screen.
  try {
    final auth = FirebaseAuth.instance;
    if (auth.currentUser == null) {
      await auth.signInAnonymously();
    }

    // Create the Firestore profile for a new guest.
    final profileService = ProfileService();
    await profileService.ensureProfileExists();

    // Restore push notifications only when the saved preference is ON.
    final profile = await profileService.profileStream().first;
    if (profile?.notificationsEnabled == true) {
      try {
        await NotificationService.instance.restoreIfEnabled();
      } catch (e) {
        debugPrint('Notification restoration failed: $e');
      }
    }
  } catch (e) {
    debugPrint('Guest authentication failed: $e');
  }

  runApp(const FriendsFamilyApp());
}

class FriendsFamilyApp extends StatefulWidget {
  const FriendsFamilyApp({super.key});

  @override
  State<FriendsFamilyApp> createState() => _FriendsFamilyAppState();
}

class _FriendsFamilyAppState extends State<FriendsFamilyApp> with WidgetsBindingObserver {
  late final StreamSubscription<Map<String, dynamic>> _tapSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _tapSubscription =
        NotificationService.instance.onNotificationTap.listen(_openNotification);

    final pending = NotificationService.instance.takePendingTap();
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openNotification(pending);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _restoreNotificationsOnResume();
    }
  }

  Future<void> _restoreNotificationsOnResume() async {
    try {
      final profile = await ProfileService().profileStream().first;
      if (profile?.notificationsEnabled == true) {
        await NotificationService.instance.restoreIfEnabled();
      }
    } catch (e) {
      debugPrint('Notification resume restoration failed: $e');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tapSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const brand = Color(0xFF6757E8);
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: "Friend's & Family",
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brand),
        scaffoldBackgroundColor: const Color(0xFFF7F7FC),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF7F7FC),
          elevation: 0,
        ),
      ),
      home: const AppShell(),
    );
  }
}
