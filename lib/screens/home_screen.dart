import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/profile_service.dart';
import '../widgets/ad_banner.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const Color brand = Color(0xFF6757E8);
  static const Color lightPurple = Color(0xFFEDE9FF);

  final ProfileService _profileService = ProfileService();

  static const String defaultNote =
      'প্রতিটি সম্পর্কের আছে আলাদা গল্প ✨\nসেই গল্পগুলোকে বাঁচিয়ে রাখুন প্রতিদিন।';

  Future<void> _editNote() async {
    final controller = TextEditingController(text: defaultNote);

    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('আপনার নিজের কথা লিখুন'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          maxLength: 200,
          decoration: const InputDecoration(
            hintText: 'আপনার মনের কথা লিখুন...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('বাতিল'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: brand,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (controller.text.trim().isEmpty) return;
              Navigator.pop(dialogContext, controller.text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (note == null || !mounted) return;

    try {
      await _profileService.updateHomeNote(note);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('আপনার লেখা সেভ হয়েছে ❤️')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('সেভ করা যায়নি: $e')),
      );
    }
  }

  Widget _profileCard(AppUser? user) {
    final name = user?.displayName.trim().isNotEmpty == true
        ? user!.displayName.trim()
        : 'Friend';

    final username = user?.username.trim() ?? '';
    final savedNote = user?.homeNote?.trim() ?? '';
    final hasSavedNote = savedNote.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE7E2FF)),
        boxShadow: [
          BoxShadow(
            color: brand.withOpacity(0.07),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'WELCOME BACK 👋',
            style: TextStyle(
              color: brand,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: lightPurple,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.person_rounded,
                  color: brand,
                  size: 32,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF26233A),
                      ),
                    ),
                    if (username.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        '@$username',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            hasSavedNote ? savedNote : defaultNote,
            style: const TextStyle(
              fontSize: 14,
              height: 1.8,
              color: Color(0xFF514C68),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Member of Friends & Family',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.black45,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!hasSavedNote)
                InkWell(
                  onTap: _editNote,
                  borderRadius: BorderRadius.circular(20),
                  child: const Padding(
                    padding: EdgeInsets.all(7),
                    child: Icon(
                      Icons.edit_rounded,
                      size: 19,
                      color: brand,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _homeAdCard() {
    return const Padding(
      padding: EdgeInsets.only(top: 20),
      child: AdBanner(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<AppUser?>(
          stream: _profileService.profileStream(),
          builder: (context, snapshot) {
            final user = snapshot.data;

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
              children: [
                _profileCard(user),
                _homeAdCard(),
                const SizedBox(height: 24),
                const Center(
                  child: Text(
                    'আপনজনের সাথে থাকুন ❤️',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF37304F),
                    ),
                  ),
                ),
                const SizedBox(height: 7),
                const Center(
                  child: Text(
                    'দূরত্ব যতই হোক, সম্পর্ক থাকুক কাছাকাছি।',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.black54,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
