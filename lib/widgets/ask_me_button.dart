import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../services/api_functions.dart';
import '../services/desktop_api_service.dart';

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
      // ويندوز مالوش Firebase، فبننادي نفس الدالة من جسر السيرفر بتاع سطح المكتب.
      final Map<String, dynamic> data;
      if (Platform.isWindows) {
        data = await DesktopApiService().call('startDirectChat', {'teacherId': widget.teacherId});
      } else {
        final r = await FirebaseFunctions.instance
            .httpsCallable('startDirectChat')
            .call<Map<String, dynamic>>({'teacherId': widget.teacherId});
        data = r.data;
      }
      if (!mounted) return;
      widget.onOpen('${data['chatId']}', '${data['title']}');
    } catch (e) {
      if (!mounted) return;
      final String? msg = e is DesktopApiException
          ? e.message
          : (e is FirebaseFunctionsException ? e.message : null);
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
