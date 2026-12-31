import 'package:flutter/material.dart';

class AdPlaceholder extends StatelessWidget {
  final String label;
  const AdPlaceholder(this.label, {super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.symmetric(vertical: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFECEAFF),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFD8D1FF)),
    ),
    child: Row(children: [
      const Icon(Icons.campaign_outlined, color: Color(0xFF6757E8)),
      const SizedBox(width: 9),
      Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
      const Text('Ad', style: TextStyle(fontSize: 11, color: Colors.black54)),
    ]),
  );
}
