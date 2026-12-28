// «الرسائل» على الأندرويد: محادثات مباشرة بين المستخدم والمُفهم/المستفهم.
// نفس مجموعة الويب بالحرف: direct_chats (participants array-contains uid) والرسائل
// في subcollection messages. الترتيب في الذاكرة على updatedAt (زي الويب) عشان
// ما نحتاجش فهرس مركّب على Firestore.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

DateTime? _asDate(dynamic v) {
  if (v == null) return null;
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  final s = v.toString();
  if (s.isEmpty) return null;
  return DateTime.tryParse(s);
}

String _timeLabel(dynamic v) {
  final d = _asDate(v);
  if (d == null) return '';
  final now = DateTime.now();
  final diff = now.difference(d);
  if (diff.inMinutes < 1) return 'الآن';
  if (diff.inHours < 1) return 'من ${diff.inMinutes} دقيقة';
  if (diff.inDays < 1) return 'من ${diff.inHours} ساعة';
  if (diff.inDays < 7) return 'من ${diff.inDays} يوم';
  return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
}

class MessagesScreen extends StatelessWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('الرسائل'), centerTitle: true),
      body: uid.isEmpty
          ? const Center(child: Text('لازم تسجل الدخول الأول'))
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('direct_chats')
                  .where('participants', arrayContains: uid)
                  .snapshots(),
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('تعذّر تحميل الرسائل: ${snap.error}', textAlign: TextAlign.center),
                    ),
                  );
                }
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final chats = snap.data!.docs.toList()
                  ..sort((a, b) {
                    final da = _asDate(a.data()['updatedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
                    final db = _asDate(b.data()['updatedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
                    return db.compareTo(da);
                  });
                if (chats.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('مفيش رسائل لسه. أول ما تبدأ محادثة مع مُفهم هتظهر هنا.',
                          textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: chats.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final d = chats[i].data();
                    final id = chats[i].id;
                    final isStudent = d['studentId'] == uid;
                    final title = isStudent
                        ? (d['teacherName'] ?? 'مُفهم').toString()
                        : (d['studentName'] ?? 'مستفهم').toString();
                    final unread = d['hasUnread'] == true && (d['lastSenderId'] ?? '') != uid;
                    return ListTile(
                      key: ValueKey('chat-$id'),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.primaryLight,
                        backgroundImage: (d['teacherAvatar'] ?? '').toString().isNotEmpty && isStudent
                            ? NetworkImage(d['teacherAvatar'].toString())
                            : null,
                        child: const Icon(Icons.person, color: AppColors.primaryDark),
                      ),
                      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                        [(d['requestTitle'] ?? '').toString(), (d['lastMessage'] ?? '').toString()]
                            .where((e) => e.isNotEmpty)
                            .join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_timeLabel(d['updatedAt']),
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
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => DirectChatScreen(chatId: id, title: title),
                      )),
                    );
                  },
                );
              },
            ),
    );
  }
}

class DirectChatScreen extends StatefulWidget {
  const DirectChatScreen({super.key, required this.chatId, required this.title});

  final String chatId;
  final String title;

  @override
  State<DirectChatScreen> createState() => _DirectChatScreenState();
}

class _DirectChatScreenState extends State<DirectChatScreen> {
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final user = FirebaseAuth.instance.currentUser;
    final text = _text.text.trim();
    if (user == null || text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final chatRef = FirebaseFirestore.instance.collection('direct_chats').doc(widget.chatId);
    try {
      await chatRef.collection('messages').add({
        'senderId': user.uid,
        'senderName': user.displayName ?? 'مستخدم',
        'text': text,
        'attachmentUrl': '',
        'createdAt': DateTime.now().toIso8601String(),
      });
      await chatRef.set({
        'lastMessage': text,
        'lastSenderId': user.uid,
        'hasUnread': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      _text.clear();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر إرسال الرسالة: $e')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), centerTitle: true),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('direct_chats')
                  .doc(widget.chatId)
                  .collection('messages')
                  .orderBy('createdAt')
                  .snapshots(),
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(child: Text('تعذّر تحميل المحادثة: ${snap.error}', textAlign: TextAlign.center));
                }
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final docs = snap.data!.docs;
                if (docs.isEmpty) {
                  return const Center(child: Text('ابدأ المحادثة بأول رسالة.', style: TextStyle(color: AppColors.muted)));
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final m = docs[i].data();
                    final mine = (m['senderId'] ?? '') == uid;
                    return Align(
                      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        constraints: const BoxConstraints(maxWidth: 320),
                        decoration: BoxDecoration(
                          color: mine ? AppColors.primaryLight : AppColors.paperDim,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!mine && (m['senderName'] ?? '').toString().isNotEmpty)
                              Text(m['senderName'].toString(),
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.muted)),
                            Text((m['text'] ?? '').toString(), style: const TextStyle(height: 1.4)),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('chat-input'),
                    controller: _text,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(hintText: 'اكتب رسالة...', border: OutlineInputBorder()),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const ValueKey('chat-send'),
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
