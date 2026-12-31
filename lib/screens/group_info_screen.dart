import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/chat_service.dart';
import '../services/user_search_service.dart';

class GroupInfoScreen extends StatefulWidget {
  final String chatId;

  const GroupInfoScreen({
    super.key,
    required this.chatId,
  });

  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  static const brand = Color(0xFF6757E8);

  final _db = FirebaseFirestore.instance;
  final _chatService = ChatService();
  final _searchService = UserSearchService();

  bool _busy = false;

  Future<void> _runAction(
    Future<void> Function() action,
    String successMessage,
  ) async {
    if (_busy) return;

    setState(() => _busy = true);

    try {
      await action();
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(successMessage)),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Operation failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addMember() async {
    final controller = TextEditingController();
    List<AppUser> results = [];
    bool searching = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> search() async {
              final query = controller.text.trim();
              if (query.isEmpty) return;

              setDialogState(() {
                searching = true;
                error = null;
                results = [];
              });

              try {
                final found = await _searchService.searchUsers(query);
                if (!dialogContext.mounted) return;

                setDialogState(() {
                  results = found;
                  searching = false;
                });
              } catch (e) {
                if (!dialogContext.mounted) return;

                setDialogState(() {
                  searching = false;
                  error = 'Search failed: $e';
                });
              }
            }

            return AlertDialog(
              title: const Text('Add group member'),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      onSubmitted: (_) => search(),
                      decoration: const InputDecoration(
                        hintText: 'Name or unique ID',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (searching)
                      const CircularProgressIndicator()
                    else if (error != null)
                      Text(error!, style: const TextStyle(color: Colors.red))
                    else
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: results.map((user) {
                            return ListTile(
                              leading: const CircleAvatar(
                                child: Icon(Icons.person),
                              ),
                              title: Text(user.displayName),
                              subtitle: Text(
                                user.uid,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () async {
                                Navigator.pop(dialogContext);
                                await _runAction(
                                  () => _chatService.addGroupMember(
                                    chatId: widget.chatId,
                                    userId: user.uid,
                                  ),
                                  '${user.displayName} added to group.',
                                );
                              },
                            );
                          }).toList(),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
                FilledButton(
                  onPressed: search,
                  child: const Text('Search'),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();
  }

  Future<void> _confirmAction({
    required String title,
    required String message,
    required String confirmText,
    required Future<void> Function() action,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmText),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _runAction(action, 'Done successfully.');
    }
  }

  Future<void> _changeGroupInfo(
    String currentName,
    String currentDescription,
  ) async {
    final nameController = TextEditingController(text: currentName);
    final descriptionController =
        TextEditingController(text: currentDescription);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit group information'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Group name'),
            ),
            TextField(
              controller: descriptionController,
              maxLength: 300,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameController.text.trim();
              if (name.isEmpty) return;

              Navigator.pop(dialogContext);

              _runAction(
                () => _chatService.updateGroupInfo(
                  chatId: widget.chatId,
                  name: name,
                  description: descriptionController.text.trim(),
                ),
                'Group information updated.',
              );
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    nameController.dispose();
    descriptionController.dispose();
  }

  Future<void> _manageMember({
    required String uid,
    required String name,
    required bool isOwner,
    required bool isAdmin,
    required bool canManage,
    required bool currentIsOwner,
  }) async {
    if (!canManage || isOwner) return;

    final options = <String>[];

    if (currentIsOwner) {
      options.add(isAdmin ? 'Remove admin role' : 'Make admin');
    }

    options.add('Remove member');

    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ...options.map(
              (option) => ListTile(
                leading: Icon(
                  option == 'Remove member'
                      ? Icons.person_remove
                      : Icons.admin_panel_settings,
                ),
                title: Text(option),
                onTap: () => Navigator.pop(context, option),
              ),
            ),
          ],
        ),
      ),
    );

    if (selected == null || !mounted) return;

    if (selected == 'Make admin') {
      await _runAction(
        () => _chatService.promoteToAdmin(
          chatId: widget.chatId,
          userId: uid,
        ),
        '$name is now an admin.',
      );
    } else if (selected == 'Remove admin role') {
      await _runAction(
        () => _chatService.removeAdmin(
          chatId: widget.chatId,
          userId: uid,
        ),
        '$name is no longer an admin.',
      );
    } else {
      await _confirmAction(
        title: 'Remove member?',
        message: 'Remove $name from this group?',
        confirmText: 'Remove',
        action: () => _chatService.removeGroupMember(
          chatId: widget.chatId,
          userId: uid,
        ),
      );
    }
  }

  Future<AppUser?> _getUser(String uid) async {
    final doc = await _db.collection('users').doc(uid).get();
    if (!doc.exists || doc.data() == null) return null;
    return AppUser.fromMap(doc.data()!);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Group Info',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _db.collection('chats').doc(widget.chatId).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Could not load group info.'));
          }

          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final data = snapshot.data!.data();

          if (data == null || data['type'] != 'group') {
            return const Center(child: Text('Group not found.'));
          }

          final name = data['name']?.toString() ?? 'Group';
          final description = data['description']?.toString() ?? '';
          final ownerId = data['ownerId']?.toString() ?? '';
          final memberIds = (data['memberIds'] as List? ?? [])
              .map((id) => id.toString())
              .toList();
          final adminIds = (data['adminIds'] as List? ?? [])
              .map((id) => id.toString())
              .toSet();

          final currentUid = _chatService.currentUid;
          final currentIsOwner = currentUid == ownerId;
          final currentIsAdmin =
              currentIsOwner || adminIds.contains(currentUid);
          final currentIsMember = memberIds.contains(currentUid);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const CircleAvatar(
                radius: 42,
                backgroundColor: Color(0xFFE8E3FF),
                child: Icon(Icons.groups, size: 42, color: brand),
              ),
              const SizedBox(height: 12),
              Center(
                child: Text(
                  name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 6),
                Center(child: Text(description, textAlign: TextAlign.center)),
              ],
              const SizedBox(height: 8),
              Center(
                child: Text(
                  '${memberIds.length} members',
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
              if (currentIsAdmin) ...[
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _busy ? null : _addMember,
                  icon: const Icon(Icons.person_add),
                  label: const Text('Add members'),
                  style: FilledButton.styleFrom(
                    backgroundColor: brand,
                    foregroundColor: Colors.white,
                  ),
                ),
                if (currentIsOwner || currentIsAdmin)
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _changeGroupInfo(name, description),
                    icon: const Icon(Icons.edit),
                    label: const Text('Edit group information'),
                  ),
              ] else ...[
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _addMember,
                  icon: const Icon(Icons.person_add),
                  label: const Text('Add members'),
                ),
              ],
              const SizedBox(height: 24),
              Text(
                'Members (${memberIds.length})',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              ...memberIds.map((uid) {
                final isOwner = uid == ownerId;
                final isAdmin = adminIds.contains(uid);
                final canManage = currentIsOwner ||
                    (currentIsAdmin && !isAdmin);

                return FutureBuilder<AppUser?>(
                  future: _getUser(uid),
                  builder: (context, userSnapshot) {
                    final user = userSnapshot.data;
                    final memberName = user?.displayName ?? 'Loading member...';

                    return Card(
                      elevation: 0,
                      color: const Color(0xFFF8F7FC),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFFE8E3FF),
                          child: Icon(
                            isOwner
                                ? Icons.workspace_premium
                                : Icons.person,
                            color: brand,
                          ),
                        ),
                        title: Text(
                          memberName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          isOwner
                              ? 'Owner'
                              : isAdmin
                                  ? 'Admin'
                                  : 'Member',
                        ),
                        trailing: canManage && !isOwner
                            ? IconButton(
                                icon: const Icon(Icons.more_vert),
                                onPressed: _busy
                                    ? null
                                    : () => _manageMember(
                                          uid: uid,
                                          name: memberName,
                                          isOwner: isOwner,
                                          isAdmin: isAdmin,
                                          canManage: canManage,
                                          currentIsOwner: currentIsOwner,
                                        ),
                              )
                            : null,
                      ),
                    );
                  },
                );
              }),
              if (currentIsMember && !currentIsOwner) ...[
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _confirmAction(
                            title: 'Leave group?',
                            message: 'Are you sure you want to leave this group?',
                            confirmText: 'Leave',
                            action: () => _chatService.leaveGroup(widget.chatId),
                          ),
                  icon: const Icon(Icons.exit_to_app, color: Colors.red),
                  label: const Text(
                    'Leave group',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
