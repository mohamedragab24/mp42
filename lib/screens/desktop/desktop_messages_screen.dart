// «الرسائل» على سطح المكتب: نفس تذاكر الدعم اللي الموبايل والويب بيستخدموها
// (supportMyTickets / supportTicketMessages / supportSendMessage) عبر جسر /api/fn.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_api_service.dart';
import '../../services/desktop_actions_service.dart';
import '../../theme/app_theme.dart';

class DesktopMessagesScreen extends StatefulWidget {
  const DesktopMessagesScreen({super.key});

  @override
  State<DesktopMessagesScreen> createState() => _DesktopMessagesScreenState();
}

class _DesktopMessagesScreenState extends State<DesktopMessagesScreen> {
  final _actions = DesktopActionsService.instance;
  List<Map<String, dynamic>> _tickets = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _actions.call('supportMyTickets');
      final items = (r['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if (!mounted) return;
      setState(() {
        _tickets = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الرسائل: $e';
        _loading = false;
      });
    }
  }

  Future<void> _compose() async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رسالة جديدة لخدمة العملاء'),
        content: TextField(
          key: const ValueKey('desktop-message-new-text'),
          controller: ctrl,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(hintText: 'اكتب رسالتك...', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('إرسال'),
          ),
        ],
      ),
    );
    if (text == null || text.isEmpty) return;
    try {
      final r = await _actions.call('supportSendMessage', {'text': text});
      final id = (r['ticketId'] ?? '').toString();
      if (!mounted) return;
      await _load();
      if (id.isNotEmpty && mounted) {
        context.push('/desktop-messages/$id');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is DesktopApiException ? e.message : 'تعذّر إرسال الرسالة')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: const Text('الرسائل'),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        actions: [
          IconButton(
            key: const ValueKey('desktop-messages-new'),
            tooltip: 'رسالة جديدة',
            onPressed: _compose,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            key: const ValueKey('desktop-messages-refresh'),
            tooltip: 'تحديث',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('حاول تاني')),
            ]),
          );
        }
        if (_tickets.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('مفيش رسائل لسه. اضغط «رسالة جديدة» وابعت لخدمة العملاء.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
            ),
          );
        }
        return DesktopPage(
          maxWidth: 900,
          child: ListView(
            children: _tickets.map((t) {
              final id = (t['id'] ?? '').toString();
              final subject = (t['subject'] ?? '').toString();
              final last = (t['lastMessage'] ?? '').toString();
              final status = (t['statusLabel'] ?? t['status'] ?? '').toString();
              final updated = (t['lastUpdate'] ?? '').toString();
              return Card(
                key: ValueKey('desktop-ticket-$id'),
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: ListTile(
                  leading: const Icon(Icons.forum_outlined, color: AppColors.primaryDark),
                  title: Text(subject.isEmpty ? 'تذكرة دعم' : subject,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text([last, if (updated.isNotEmpty) updated].where((e) => e.isNotEmpty).join(' · ')),
                  trailing: Text(arabicStatus(status), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: id.isEmpty ? null : () => context.push('/desktop-messages/$id'),
                ),
              );
            }).toList(),
          ),
        );
      }),
    );
  }
}

/// محادثة تذكرة واحدة: الرسائل + مربع إرسال.
class DesktopTicketScreen extends StatefulWidget {
  const DesktopTicketScreen({super.key, required this.ticketId});

  final String ticketId;

  @override
  State<DesktopTicketScreen> createState() => _DesktopTicketScreenState();
}

class _DesktopTicketScreenState extends State<DesktopTicketScreen> {
  final _actions = DesktopActionsService.instance;
  final _text = TextEditingController();
  List<Map<String, dynamic>> _messages = const [];
  Map<String, dynamic> _ticket = const {};
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await _actions.call('supportTicketMessages', {'ticketId': widget.ticketId});
      if (!mounted) return;
      setState(() {
        _ticket = (r['ticket'] as Map?)?.cast<String, dynamic>() ?? const {};
        _messages = (r['messages'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل المحادثة';
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    try {
      await _actions.call('supportSendMessage', {'text': text});
      _text.clear();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is DesktopApiException ? e.message : 'تعذّر إرسال الرسالة')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subject = (_ticket['subject'] ?? '').toString();
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: Text(subject.isEmpty ? 'محادثة' : subject),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
        }
        return DesktopPage(
          maxWidth: 900,
          child: Column(children: [
            Expanded(
              child: ListView(
                children: _messages.map((m) {
                  final isAdmin = m['isAdmin'] == true;
                  final text = (m['text'] ?? '').toString();
                  final who = (m['senderName'] ?? '').toString();
                  final at = (m['createdAt'] ?? '').toString();
                  return Align(
                    alignment: isAdmin ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                    child: Card(
                      color: isAdmin ? AppColors.paperDim : AppColors.primaryLight,
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (who.isNotEmpty)
                              Text(who, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                            Text(text, style: const TextStyle(height: 1.5)),
                            if (at.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(at, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('desktop-ticket-input'),
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    hintText: 'اكتب رسالتك...',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _sending ? null : _send(),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                key: const ValueKey('desktop-ticket-send'),
                onPressed: _sending ? null : _send,
                icon: const Icon(Icons.send),
                label: const Text('إرسال'),
              ),
            ]),
          ]),
        );
      }),
    );
  }
}
