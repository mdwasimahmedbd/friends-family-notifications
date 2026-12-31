import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/call_service.dart';
import 'home_screen.dart';
import 'chats_screen.dart';
import 'calls_screen.dart';
import 'profile_screen.dart';
import 'call_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int selected = 0;
  final CallService _callService = CallService();

  final List<Widget> screens = const [
    HomeScreen(),
    ChatsScreen(),
    CallsScreen(),
    ProfileScreen(),
  ];

  Widget _incomingCallOverlay() {
    return StreamBuilder<
        List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: _callService.watchIncomingCalls(),
      builder: (context, snapshot) {
        final incoming = snapshot.data ?? [];
        if (incoming.isEmpty) return const SizedBox.shrink();

        final call = incoming.first;
        final data = call.data();
        final callerId = data['callerId']?.toString() ?? '';
        final isVideo = data['type'] == 'video';

        return Positioned(
          top: 8,
          left: 12,
          right: 12,
          child: SafeArea(
            child: Material(
              elevation: 8,
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              child: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                future: FirebaseFirestore.instance
                    .collection('users')
                    .doc(callerId)
                    .get(),
                builder: (context, profileSnapshot) {
                  final profile = profileSnapshot.data?.data();
                  final callerName =
                      profile?['displayName']?.toString().trim() ?? '';
                  final name = callerName.isEmpty ? 'Friend' : callerName;

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        const CircleAvatar(
                          child: Icon(Icons.call_received),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Incoming call',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(
                                '$name • ${isVideo ? 'Video' : 'Audio'} call',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Reject',
                          onPressed: () async {
                            try {
                              await _callService.rejectCall(call.id);
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Reject failed: $e')),
                                );
                              }
                            }
                          },
                          icon: const Icon(
                            Icons.call_end,
                            color: Colors.red,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Accept',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => CallScreen(
                                  peerId: callerId,
                                  peerName: name,
                                  type: isVideo ? 'video' : 'audio',
                                  incomingCallId: call.id,
                                ),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.call,
                            color: Colors.green,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          IndexedStack(
            index: selected,
            children: screens,
          ),
          _incomingCallOverlay(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 72,
        selectedIndex: selected,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        animationDuration: const Duration(milliseconds: 300),
        onDestinationSelected: (value) {
          setState(() => selected = value);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline_rounded),
            selectedIcon: Icon(Icons.chat_rounded),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.call_outlined),
            selectedIcon: Icon(Icons.call_rounded),
            label: 'Calls',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
