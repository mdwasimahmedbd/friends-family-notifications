import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/chat_service.dart';
import '../services/user_search_service.dart';

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  static const brand = Color(0xFF6757E8);

  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _searchController = TextEditingController();

  final _chatService = ChatService();
  final _searchService = UserSearchService();

  final Map<String, AppUser> _selectedUsers = {};
  List<AppUser> _results = [];

  bool _searching = false;
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _searchUsers() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _searching = true;
      _error = null;
      _results = [];
    });

    try {
      final users = await _searchService.searchUsers(query);
      if (!mounted) return;

      setState(() {
        _results = users;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = 'Could not search users: $e';
      });
    }
  }

  void _toggleUser(AppUser user) {
    setState(() {
      if (_selectedUsers.containsKey(user.uid)) {
        _selectedUsers.remove(user.uid);
      } else {
        _selectedUsers[user.uid] = user;
      }
    });
  }

  Future<void> _createGroup() async {
    final name = _nameController.text.trim();

    if (name.isEmpty) {
      setState(() => _error = 'Please enter a group name.');
      return;
    }

    if (_selectedUsers.isEmpty) {
      setState(() => _error = 'Select at least one member.');
      return;
    }

    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      final chatId = await _chatService.createGroup(
        name: name,
        description: _descriptionController.text,
        memberIds: _selectedUsers.keys.toList(),
      );

      if (!mounted) return;
      Navigator.pop(context, chatId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = 'Group creation failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Create Group',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameController,
            maxLength: 60,
            decoration: InputDecoration(
              labelText: 'Group name',
              hintText: 'Enter a group name',
              prefixIcon: const Icon(Icons.groups, color: brand),
              filled: true,
              fillColor: const Color(0xFFF5F3FF),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descriptionController,
            maxLength: 300,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: 'Group description',
              hintText: 'What is this group about? (Optional)',
              alignLabelWithHint: true,
              filled: true,
              fillColor: const Color(0xFFF5F3FF),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Add Members',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _searchUsers(),
                  decoration: InputDecoration(
                    hintText: 'Search by name or unique ID',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: const Color(0xFFF5F3FF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _searching ? null : _searchUsers,
                style: IconButton.styleFrom(
                  backgroundColor: brand,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.search),
              ),
            ],
          ),
          if (_selectedUsers.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              'Selected Members (${_selectedUsers.length})',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _selectedUsers.values.map((user) {
                return Chip(
                  avatar: const Icon(Icons.person, size: 18),
                  label: Text(user.displayName),
                  deleteIcon: const Icon(Icons.close, size: 18),
                  onDeleted: () => _toggleUser(user),
                  backgroundColor: const Color(0xFFECE8FF),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 16),
          if (_searching)
            const Center(child: CircularProgressIndicator())
          else if (_results.isNotEmpty)
            ..._results.map((user) {
              final selected = _selectedUsers.containsKey(user.uid);

              return Card(
                elevation: 0,
                color: selected
                    ? const Color(0xFFECE8FF)
                    : const Color(0xFFF8F7FC),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFE8E3FF),
                    child: Icon(Icons.person, color: brand),
                  ),
                  title: Text(
                    user.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'ID: ${user.uid}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Icon(
                    selected ? Icons.check_circle : Icons.add_circle_outline,
                    color: brand,
                  ),
                  onTap: () => _toggleUser(user),
                ),
              );
            })
          else if (_searchController.text.trim().isNotEmpty &&
              !_searching)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: Text('No users found')),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(color: Colors.red),
            ),
          ],
          const SizedBox(height: 28),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _creating ? null : _createGroup,
              style: FilledButton.styleFrom(
                backgroundColor: brand,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: _creating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.groups),
              label: Text(
                _creating ? 'Creating...' : 'Create Group',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
