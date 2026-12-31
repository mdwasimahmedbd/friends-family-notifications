import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/chat_service.dart';
import '../services/user_search_service.dart';
import '../widgets/native_chat_ad.dart';
import 'create_group_screen.dart';
import 'group_chat_screen.dart';
import 'private_chat_screen.dart';

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key});

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  static const brand = Color(0xFF6757E8);

  final TextEditingController _searchController = TextEditingController();
  final UserSearchService _searchService = UserSearchService();
  final ChatService _chatService = ChatService();

  List<AppUser> _results = [];
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _searchUsers() async {
    final query = _searchController.text.trim();

    if (query.isEmpty) {
      setState(() {
        _results = [];
        _searched = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _searched = true;
      _error = null;
      _results = [];
    });

    try {
      final users = await _searchService.searchUsers(query);
      if (!mounted) return;

      setState(() {
        _results = users;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = 'Search failed: $e';
      });
    }
  }

  Future<void> _openChat(AppUser user) async {
    try {
      final chatId = await _chatService.openPrivateChat(user.uid);

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PrivateChatScreen(
            chatId: chatId,
            otherUid: user.uid,
            otherName: user.displayName,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open chat: $e')),
      );
    }
  }

  Future<void> _openGroup(String chatId) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GroupChatScreen(chatId: chatId),
      ),
    );
  }

  Future<void> _createGroup() async {
    final chatId = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const CreateGroupScreen(),
      ),
    );

    if (!mounted || chatId == null) return;

    await _openGroup(chatId);
  }

  Future<AppUser?> _getOtherUser(List<dynamic> memberIds) async {
    final otherUid = memberIds.whereType<String>().firstWhere(
          (uid) => uid != _chatService.currentUid,
          orElse: () => '',
        );

    if (otherUid.isEmpty) return null;

    final document = await FirebaseFirestore.instance
        .collection('users')
        .doc(otherUid)
        .get();

    if (!document.exists || document.data() == null) return null;

    return AppUser.fromMap(document.data()!);
  }

  Widget _buildChatItem(
    QueryDocumentSnapshot<Map<String, dynamic>> chat,
  ) {
    final data = chat.data();
    final type = data['type']?.toString() ?? 'private';
    final lastMessage = data['lastMessage'] as String? ??
        'Start a conversation';

    if (type == 'group') {
      final members = data['memberIds'] as List<dynamic>? ?? [];
      final groupName = data['name']?.toString() ?? 'Group';

      return ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE8E3FF),
          child: Icon(Icons.groups, color: brand),
        ),
        title: Text(
          groupName,
          style: const TextStyle(fontWeight: FontWeight.bold),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${members.length} members • $lastMessage',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openGroup(chat.id),
      );
    }

    final members = data['memberIds'] as List<dynamic>? ?? [];

    return FutureBuilder<AppUser?>(
      future: _getOtherUser(members),
      builder: (context, userSnapshot) {
        final user = userSnapshot.data;

        if (userSnapshot.connectionState == ConnectionState.waiting) {
          return const ListTile(
            leading: CircleAvatar(
              backgroundColor: Color(0xFFE8E3FF),
              child: Icon(Icons.person, color: brand),
            ),
            title: Text('Loading conversation...'),
          );
        }

        if (user == null) return const SizedBox.shrink();

        return ListTile(
          leading: const CircleAvatar(
            backgroundColor: Color(0xFFE8E3FF),
            child: Icon(Icons.person, color: brand),
          ),
          title: Text(
            user.displayName,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            lastMessage,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openChat(user),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Chats',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'Create group',
            onPressed: _createGroup,
            icon: const Icon(Icons.group_add, color: brand),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _searchUsers(),
              decoration: InputDecoration(
                hintText: 'Search by name or unique ID',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: _searchUsers,
                ),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (_loading)
            const LinearProgressIndicator()
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.red),
              ),
            ),
          if (_searched)
            Expanded(
              child: _results.isEmpty && !_loading
                  ? const Center(child: Text('No users found'))
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final user = _results[index];

                        return ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFE8E3FF),
                            child: Icon(Icons.person, color: brand),
                          ),
                          title: Text(
                            user.displayName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: SelectableText('ID: ${user.uid}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _openChat(user),
                        );
                      },
                    ),
            )
          else
            Expanded(
              child: StreamBuilder<
                  QuerySnapshot<Map<String, dynamic>>>(
                stream: _chatService.myChats(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                      child: Text('Could not load your chats.'),
                    );
                  }

                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  final chats = [...(snapshot.data?.docs ?? [])];
                  chats.sort((a, b) {
                    final aTime = (a.data()['updatedAt'] as Timestamp?)
                            ?.millisecondsSinceEpoch ??
                        0;
                    final bTime = (b.data()['updatedAt'] as Timestamp?)
                            ?.millisecondsSinceEpoch ??
                        0;
                    return bTime.compareTo(aTime);
                  });

                  if (chats.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.chat_bubble_outline,
                              size: 48,
                              color: brand,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'No conversations yet.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Search for someone or create a group.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _createGroup,
                              icon: const Icon(Icons.group_add),
                              label: const Text('Create Group'),
                              style: FilledButton.styleFrom(
                                backgroundColor: brand,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    itemCount: chats.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return const NativeChatAd();
                      }
                      return _buildChatItem(chats[index - 1]);
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
