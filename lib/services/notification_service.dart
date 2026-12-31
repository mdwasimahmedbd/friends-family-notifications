import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;

  final StreamController<Map<String, dynamic>> _tapController =
      StreamController<Map<String, dynamic>>.broadcast();

  Map<String, dynamic>? _pendingTap;

  Stream<Map<String, dynamic>> get onNotificationTap =>
      _tapController.stream;

  void _emitTap(Map<String, dynamic> data) {
    if (_tapController.hasListener) {
      _tapController.add(data);
    } else {
      _pendingTap = data;
    }
  }

  Map<String, dynamic>? takePendingTap() {
    final data = _pendingTap;
    _pendingTap = null;
    return data;
  }

  // Called immediately after Firebase initialization.
  // FCM auto-init stays disabled until the user opts in.
  Future<void> prepareForStartup() async {
    await _messaging.setAutoInitEnabled(false);
  }

  bool _localInitialized = false;
  bool _listenersRegistered = false;
  bool _disableInProgress = false;

  int _registrationGeneration = 0;
  int? _registrationFutureGeneration;
  Future<bool>? _registrationFuture;

  DocumentReference<Map<String, dynamic>> _tokenRef(String token) {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    return _db
        .collection('users')
        .doc(uid)
        .collection('deviceTokens')
        .doc(token);
  }

  Future<void> _initializeLocalNotifications() async {
    if (_localInitialized) return;

    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );

    await _local.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;

        try {
          final data = jsonDecode(payload);
          if (data is Map<String, dynamic>) {
            _emitTap(data);
          }
        } catch (_) {}
      },
    );

    const channel = AndroidNotificationChannel(
      'friends_family_notifications',
      "Friend's & Family",
      description: 'Messages and incoming call notifications',
      importance: Importance.high,
    );

    final android = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    await android?.createNotificationChannel(channel);
    final launchDetails = await _local.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true) {
      final payload = launchDetails?.notificationResponse?.payload;
      if (payload != null && payload.isNotEmpty) {
        try {
          final data = jsonDecode(payload);
          if (data is Map<String, dynamic>) {
            _emitTap(data);
          }
        } catch (_) {}
      }
    }

    _localInitialized = true;
  }

  Future<void> _saveToken(
    String token, {
    required int generation,
  }) async {
    if (_disableInProgress ||
        generation != _registrationGeneration ||
        token.isEmpty) {
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await _db
        .collection('users')
        .doc(user.uid)
        .collection('deviceTokens')
        .doc(token)
        .set({
      'token': token,
      'platform': 'android',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<bool> enable() async {
    final generation = _registrationGeneration;

    if (_disableInProgress) return false;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;

    final permission = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    if (generation != _registrationGeneration || _disableInProgress) {
      return false;
    }

    if (permission.authorizationStatus != AuthorizationStatus.authorized &&
        permission.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }

    await _messaging.setAutoInitEnabled(true);

    if (generation != _registrationGeneration || _disableInProgress) {
      if (!_disableInProgress) {
        await _messaging.setAutoInitEnabled(false);
      }
      return false;
    }

    final registered = await _registerTokenAndListeners(generation);

    if (!registered &&
        generation == _registrationGeneration &&
        !_disableInProgress) {
      await disable();
    }

    return registered;
  }

  // Restore notifications only when the saved preference is ON.
  // Never display a new permission prompt during restoration.
  Future<void> restoreIfEnabled() async {
    final generation = _registrationGeneration;

    if (_disableInProgress) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final settings = await _messaging.getNotificationSettings();

    if (generation != _registrationGeneration || _disableInProgress) {
      return;
    }

    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      await disable();
      return;
    }

    await _messaging.setAutoInitEnabled(true);

    if (generation != _registrationGeneration || _disableInProgress) {
      if (!_disableInProgress) {
        await _messaging.setAutoInitEnabled(false);
      }
      return;
    }

    final registered = await _registerTokenAndListeners(generation);

    if (!registered &&
        generation == _registrationGeneration &&
        !_disableInProgress) {
      await disable();
    }
  }

  Future<bool> _registerTokenAndListeners(int generation) async {
    if (_disableInProgress || generation != _registrationGeneration) {
      return false;
    }

    if (_listenersRegistered) return true;

    final pending = _registrationFuture;

    if (pending != null) {
      if (_registrationFutureGeneration == generation) {
        return pending;
      }

      try {
        await pending;
      } catch (_) {}

      if (_disableInProgress || generation != _registrationGeneration) {
        return false;
      }

      if (_listenersRegistered) return true;
    }

    final future = _performRegistration(generation);
    _registrationFuture = future;
    _registrationFutureGeneration = generation;

    try {
      return await future;
    } finally {
      if (identical(_registrationFuture, future)) {
        _registrationFuture = null;
        _registrationFutureGeneration = null;
      }
    }
  }

  Future<bool> _performRegistration(int generation) async {
    bool isCurrent() =>
        !_disableInProgress && generation == _registrationGeneration;

    await _initializeLocalNotifications();
    if (!isCurrent()) return false;

    await _openedSubscription?.cancel();
    if (!isCurrent()) return false;

    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      (message) => _emitTap(message.data),
    );

    final initialMessage = await _messaging.getInitialMessage();
    if (!isCurrent()) return false;

    if (initialMessage != null) {
      _emitTap(initialMessage.data);
    }

    final token = await _messaging.getToken();
    if (!isCurrent()) return false;

    if (token == null || token.isEmpty) return false;

    await _saveToken(token, generation: generation);
    if (!isCurrent()) return false;

    await _tokenSubscription?.cancel();
    if (!isCurrent()) return false;

    _tokenSubscription = _messaging.onTokenRefresh.listen((newToken) {
      _saveToken(newToken, generation: generation).catchError((error) {
        print('Could not save refreshed FCM token: $error');
      });
    });

    await _messageSubscription?.cancel();
    if (!isCurrent()) return false;

    _messageSubscription = FirebaseMessaging.onMessage.listen((message) {
      _showForegroundNotification(message);
    });

    _listenersRegistered = true;
    return true;
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    if (!_listenersRegistered || _disableInProgress) return;

    final notification = message.notification;
    if (notification == null) return;

    await _initializeLocalNotifications();

    if (!_listenersRegistered || _disableInProgress) return;

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'friends_family_notifications',
        "Friend's & Family",
        channelDescription: 'Messages and incoming call notifications',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    await _local.show(
      message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch,
      notification.title,
      notification.body,
      details,
      payload: jsonEncode(message.data),
    );
  }

  static const String _workerUrl = String.fromEnvironment(
    'NOTIFICATION_WORKER_URL',
    defaultValue: '',
  );

  Future<void> _sendWorkerEvent(Map<String, String> event) async {
    try {
      if (_workerUrl.isEmpty) return;

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) return;

      final response = await http
          .post(
            Uri.parse(_workerUrl),
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(event),
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        print('Notification Worker returned: ${response.statusCode}');
      }
    } catch (e) {
      // Notification delivery must never interrupt messaging or calling.
      print('Notification Worker request failed: $e');
    }
  }

  Future<void> notifyMessage({
    required String chatId,
    required String messageId,
  }) async {
    await _sendWorkerEvent({
      'type': 'message',
      'chatId': chatId,
      'messageId': messageId,
    });
  }

  Future<void> notifyCall(String callId) async {
    await _sendWorkerEvent({
      'type': 'call',
      'callId': callId,
    });
  }

  Future<void> disable() async {
    if (_disableInProgress) return;

    _disableInProgress = true;
    _registrationGeneration++;

    try {
      try {
        await _messaging.setAutoInitEnabled(false);
      } catch (e) {
        print('Could not disable FCM auto-init: $e');
      }

      final pendingRegistration = _registrationFuture;

      if (pendingRegistration != null) {
        try {
          await pendingRegistration;
        } catch (_) {}
      }

      _listenersRegistered = false;

      final opened = _openedSubscription;
      _openedSubscription = null;
      try {
        await opened?.cancel();
      } catch (e) {
        print('Could not cancel notification tap listener: $e');
      }

      final tokenListener = _tokenSubscription;
      _tokenSubscription = null;
      try {
        await tokenListener?.cancel();
      } catch (e) {
        print('Could not cancel token listener: $e');
      }

      final messageListener = _messageSubscription;
      _messageSubscription = null;
      try {
        await messageListener?.cancel();
      } catch (e) {
        print('Could not cancel message listener: $e');
      }

      try {
        await _local.cancelAll();
      } catch (e) {
        print('Could not cancel local notifications: $e');
      }

      try {
        final user = FirebaseAuth.instance.currentUser;

        if (user != null) {
          final token = await _messaging.getToken();

          if (token != null && token.isNotEmpty) {
            await _db
                .collection('users')
                .doc(user.uid)
                .collection('deviceTokens')
                .doc(token)
                .delete();
          }
        }
      } catch (e) {
        print('Could not delete Firestore device token: $e');
      }

      try {
        await _messaging.deleteToken();
      } catch (e) {
        print('Could not delete FCM token: $e');
      }

      _listenersRegistered = false;
    } finally {
      _disableInProgress = false;
    }
  }
}
