import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/notifications_service.dart';

/// جرس الإشعارات بعدّاد غير المقروء.
/// العدّاد بيتحسب من إشعارات المستخدم غير المقروءة نفسها (مش من حقل ممكن يعلق).
class NotificationsBell extends StatefulWidget {
  const NotificationsBell({super.key});

  @override
  State<NotificationsBell> createState() => _NotificationsBellState();
}

class _NotificationsBellState extends State<NotificationsBell> {
  int? _fallback;

  @override
  void initState() {
    super.initState();
    _loadFallback();
  }

  Future<void> _loadFallback() async {
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final c = await NotificationsService.instance.unreadCount();
      if (mounted) setState(() => _fallback = c);
    } catch (_) {
      // مشكلة شبكة: منعرضش عدّاد غلط، الجرس بيفضل شغال.
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();
    // العدّاد من الإشعارات نفسها مش من حقل unreadNotifications، لأن الحقل كان بيتزود
    // عند الإنشاء وبيفضل ثابت (دالة markNotificationsRead مش منشورة)، فكان الجرس
    // بيفضل فيه +1 بعد ما المستخدم يفتح الإشعارات.
    final stream = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('notifications')
        .limit(200)
        .snapshots();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        int? count;
        if (snap.hasData) {
          count = snap.data!.docs.where((d) {
            final m = d.data();
            return m['read'] != true && m['archived'] != true && m['deleted'] != true;
          }).length;
        }
        final shown = count ?? _fallback ?? 0;
        return IconButton(
          tooltip: 'الإشعارات',
          onPressed: () => context.push('/notifications'),
          icon: Badge(
            isLabelVisible: shown > 0,
            label: Text(shown > 99 ? '99+' : shown.toString()),
            child: const Icon(Icons.notifications_none),
          ),
        );
      },
    );
  }
}
