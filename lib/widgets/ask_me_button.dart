import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/api_functions.dart';

/// زر «استفهم مني الآن»: السيرفر بيفتح المحادثة، و[onOpen] بيعرضها.
class AskMeButton extends StatefulWidget {
  const AskMeButton({super.key, required this.teacherId, required this.onOpen});

  final String teacherId;
  final void Function(String chatId, String title) onOpen;

  @override
  State<AskMeButton> createState() => _AskMeButtonState();
}

class _AskMeButtonState extends State<AskMeButton> {
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      final r = await FirebaseFunctions.instance
          .httpsCallable('startDirectChat')
          .call<Map<String, dynamic>>({'teacherId': widget.teacherId});
      if (!mounted) return;
      widget.onOpen('${r.data['chatId']}', '${r.data['title']}');
    } catch (e) {
      if (!mounted) return;
      final msg = e is FirebaseFunctionsException ? e.message : null;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg ?? 'المحادثة ماتفتحتش. جرّب تاني.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      key: const ValueKey('ask-me-now'),
      onPressed: _busy ? null : _start,
      icon: _busy
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.chat_bubble_outline),
      label: const Text('استفهم مني الآن'),
    );
  }
}
