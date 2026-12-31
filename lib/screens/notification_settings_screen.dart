import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/notification_service.dart';
import '../services/profile_service.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  final ProfileService _profileService = ProfileService();

  bool _saving = false;

  Future<void> _changeNotifications(bool enabled) async {
    if (_saving) return;

    setState(() => _saving = true);

    try {
      if (enabled) {
        final granted = await NotificationService.instance.enable();

        if (!granted) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Notification permission was not granted.'),
            ),
          );
          return;
        }

        await _profileService.setNotificationsEnabled(true);
      } else {
        await _profileService.setNotificationsEnabled(false);
        await NotificationService.instance.disable();
      }
    } catch (e) {
      if (enabled) {
        try {
          await NotificationService.instance.disable();
        } catch (_) {}
        try {
          await _profileService.setNotificationsEnabled(false);
        } catch (_) {}
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update notifications: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildSettings(AppUser? user) {
    final enabled = user?.notificationsEnabled ?? false;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: const Text(
              'Notifications',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              enabled
                  ? 'Messages and incoming call notifications are enabled.'
                  : 'All phone notifications are turned off.',
            ),
            value: enabled,
            onChanged: _saving ? null : _changeNotifications,
          ),
        ),
        if (_saving)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'When notifications are off, incoming calls will still appear '
            'inside the app while it is open.',
            style: TextStyle(color: Colors.black54, fontSize: 13),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Notifications',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: StreamBuilder<AppUser?>(
        stream: _profileService.profileStream(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Text('Could not load settings: ${snapshot.error}'),
            );
          }

          return _buildSettings(snapshot.data);
        },
      ),
    );
  }
}
