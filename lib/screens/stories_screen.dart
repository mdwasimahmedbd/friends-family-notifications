import 'package:flutter/material.dart';
import '../widgets/ad_placeholder.dart';

class StoriesScreen extends StatelessWidget {
  const StoriesScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Stories', style: TextStyle(fontWeight: FontWeight.bold))),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Share a moment with friends and family. Stories are intended to expire after 24 hours.',
        style: TextStyle(color: Colors.black54)),
      const SizedBox(height: 18),
      OutlinedButton.icon(onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Connect image/video upload to enable stories.'))),
        icon: const Icon(Icons.add_a_photo), label: const Text('Create story')),
      const SizedBox(height: 20),
      const AdPlaceholder('Sponsored story placement between stories'),
      const Center(child: Padding(
        padding: EdgeInsets.all(30),
        child: Text('No stories yet', style: TextStyle(color: Colors.black45)),
      )),
    ]),
  );
}
