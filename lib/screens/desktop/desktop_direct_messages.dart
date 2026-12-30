// «الرسائل» على ويندوز = محادثات مباشرة (direct_chats) زي الويب والموبايل،
// مش تذاكر دعم. كل حاجة عبر دوال onCall لأن ويندوز مالوش Firestore:
//   listDirectChats {} -> {chats:[{id, participants[], studentId, teacherId,
//     studentName, teacherName, teacherAvatar, requestTitle, lastMessage,
//     lastSenderId, hasUnread, updatedAtMs, updatedAt}]}
//   directChatMessages {chatId} -> {messages:[{id, senderId, senderName, text,
//     attachmentUrl|null, createdAt, createdAtMs}]}
//   sendDirectMessage {chatId, text} -> {ok, id}
//   directChatUnreadCount {} -> {count}
import 'package:flutter/material.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

class DesktopDirectMessagesScreen extends StatefulWidget {
  const DesktopDirectMessagesScreen({super.key, this.initialChatId = ''});

  final String initialChatId;

  @override
  State<DesktopDirectMessagesScreen> createState() => _DesktopDirectMessagesScreenState();
}

class _DesktopDirectMessagesScreenState extends State<DesktopDirectMessagesScreen> {
  final _actions = DesktopActionsService.instance;

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _chats = const [];
  String _uid = '';
  late String _selectedId = widget.initialChatId;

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
      final r = await _actions.call('listDirectChats', const {});
      final raw = r['chats'] ?? r['items'] ?? const [];
      final chats = (raw is List ? raw : const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      // مش محتاجين uid من السيرفر: hasUnread/lastSenderId كفاية للعرض.
      if (!mounted) return;
      setState(() {
        _chats = chats;
        _loading = false;
        if (_selectedId.isEmpty && chats.isNotEmpty) _selectedId = (chats.first['id'] ?? '').toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الرسائل: $e';
        _loading = false;
      });
    }
  }

  Map<String, dynamic>? get _selected {
    for (final c in _chats) {
      if ((c['id'] ?? '').toString() == _selectedId) return c;
    }
    return null;
  }

  String _otherName(Map<String, dynamic> chat) {
    // السيرفر بيرجّع الاسمين، وبنعرض التاني غير صاحب الحساب. لو مش عارفين
    // مين صاحب الحساب، بنعرض الاسم اللي موجود.
    final teacher = (chat['teacherName'] ?? '').toString().trim();
    final student = (chat['studentName'] ?? '').toString().trim();
    if (_uid.isNotEmpty) {
      if ((chat['studentId'] ?? '').toString() == _uid) return teacher.isEmpty ? 'مُفهم' : teacher;
      if ((chat['teacherId'] ?? '').toString() == _uid) return student.isEmpty ? 'مستفهم' : student;
    }
    return teacher.isNotEmpty ? teacher : (student.isNotEmpty ? student : 'محادثة');
  }

  String _timeLabel(dynamic ms) {
    final v = ms is num ? ms.toInt() : int.tryParse('$ms');
    if (v == null || v <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(v);
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'الآن';
    if (diff.inHours < 1) return 'من ${diff.inMinutes} دقيقة';
    if (diff.inDays < 1) return 'من ${diff.inHours} ساعة';
    if (diff.inDays < 7) return 'من ${diff.inDays} يوم';
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الرسائل'),
        centerTitle: true,
        actions: [
          IconButton(
            key: const ValueKey('direct-messages-refresh'),
            tooltip: 'تحديث',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                ]),
              ),
            );
          }
          if (_chats.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('مفيش رسائل لسه. أول ما تبدأ محادثة مع مُفهم هتظهر هنا.',
                    textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
              ),
            );
          }
          return Row(children: [
            SizedBox(
              width: 320,
              child: ListView.separated(
                itemCount: _chats.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final c = _chats[i];
                  final id = (c['id'] ?? '').toString();
                  final unread = c['hasUnread'] == true;
                  final active = id == _selectedId;
                  return ListTile(
                    key: ValueKey('direct-chat-$id'),
                    selected: active,
                    selectedTileColor: AppColors.primaryLight.withOpacity(0.35),
                    leading: CircleAvatar(
                      backgroundColor: AppColors.primaryLight,
                      backgroundImage: (c['teacherAvatar'] ?? '').toString().isNotEmpty
                          ? NetworkImage(c['teacherAvatar'].toString())
                          : null,
                      child: const Icon(Icons.person, color: AppColors.primaryDark),
                    ),
                    title: Text(_otherName(c), style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      [(c['requestTitle'] ?? '').toString(), (c['lastMessage'] ?? '').toString()]
                          .where((e) => e.isNotEmpty)
                          .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(_timeLabel(c['updatedAtMs']),
                            style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                        if (unread)
                          Container(
                            margin: const EdgeInsets.only(top: 4),
                            width: 9,
                            height: 9,
                            decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                          ),
                      ],
                    ),
                    onTap: () => setState(() => _selectedId = id),
                  );
                },
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: _selected == null
                  ? const Center(child: Text('اختار محادثة من الشمال.', style: TextStyle(color: AppColors.muted)))
                  : _DirectThread(
                      key: ValueKey('thread-$_selectedId'),
                      chatId: _selectedId,
                      title: _otherName(_selected!),
                      actions: _actions,
                      onSent: _load,
                    ),
            ),
          ]);
        },
      ),
    );
  }
}

class _DirectThread extends StatefulWidget {
  const _DirectThread({
    super.key,
    required this.chatId,
    required this.title,
    required this.actions,
    required this.onSent,
  });

  final String chatId;
  final String title;
  final DesktopActionsService actions;
  final Future<void> Function() onSent;

  @override
  State<_DirectThread> createState() => _DirectThreadState();
}

class _DirectThreadState extends State<_DirectThread> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  bool _loading = true;
  bool _sending = false;
  String? _error;
  List<Map<String, dynamic>> _messages = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.actions.call('directChatMessages', {'chatId': widget.chatId});
      final raw = r['messages'] ?? r['items'] ?? const [];
      final msgs = (raw is List ? raw : const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList()
        ..sort((a, b) {
          int ms(Map<String, dynamic> m) {
            final v = m['createdAtMs'];
            return v is num ? v.toInt() : int.tryParse('$v') ?? 0;
          }

          return ms(a).compareTo(ms(b));
        });
      if (!mounted) return;
      setState(() {
        _messages = msgs;
        _loading = false;
      });
      _scrollToEnd();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل المحادثة: $e';
        _loading = false;
      });
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.actions.call('sendDirectMessage', {'chatId': widget.chatId, 'text': text});
      _text.clear();
      if (!mounted) return;
      setState(() => _sending = false);
      await _load();
      await widget.onSent();
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر إرسال الرسالة: $e'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Row(children: [
          Expanded(child: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          IconButton(tooltip: 'تحديث', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ]),
      ),
      const Divider(height: 1),
      Expanded(
        child: Builder(builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
              ),
            );
          }
          if (_messages.isEmpty) {
            return const Center(child: Text('ابدأ المحادثة بأول رسالة.', style: TextStyle(color: AppColors.muted)));
          }
          return ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(16),
            itemCount: _messages.length,
            itemBuilder: (context, i) {
              final m = _messages[i];
              final sender = (m['senderName'] ?? '').toString();
              final text = (m['text'] ?? '').toString();
              final attachment = (m['attachmentUrl'] ?? '').toString();
              return Card(
                elevation: 0,
                color: AppColors.paperDim,
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (sender.isNotEmpty)
                      Text(sender, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.muted)),
                    if (text.isNotEmpty) Text(text, style: const TextStyle(height: 1.5)),
                    if (attachment.isNotEmpty)
                      SelectableText(attachment,
                          style: const TextStyle(fontSize: 12, color: AppColors.primaryDark, height: 1.4)),
                  ]),
                ),
              );
            },
          );
        }),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const ValueKey('direct-message-input'),
              controller: _text,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              decoration: const InputDecoration(hintText: 'اكتب رسالة...', border: OutlineInputBorder()),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            key: const ValueKey('direct-message-send'),
            onPressed: _sending ? null : _send,
            icon: _sending
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send, size: 18),
            label: const Text('إرسال'),
          ),
        ]),
      ),
    ]);
  }
}
