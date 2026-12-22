import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'api_functions.dart';

/// إشعارات المستخدم: القراءة من `users/{uid}/notifications`، والتحديد عبر دوال السيرفر،
/// والأرشفة والحذف من عند المستخدم فقط (مفيش أي كتابة إشعارات جديدة من التطبيق).
class NotificationsService {
  NotificationsService._();
  static final NotificationsService instance = NotificationsService._();

  CollectionReference<Map<String, dynamic>>? _col() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return null;
    return FirebaseFirestore.instance.collection('users').doc(uid).collection('notifications');
  }

  Future<Map<String, dynamic>> _call(String name, [Map<String, dynamic> data = const {}]) async {
    final r = await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(name).call<Map<String, dynamic>>(data);
    return Map<String, dynamic>.from(r.data);
  }

  /// تحديد إشعارات كمقروءة. من غير [ids] يعني الكل. ترجع عدد اللي اتحدد.
  /// الدوال السحابية (markNotificationsRead) مش منشورة، فبعد فشل النداء بنحدد من
  /// العميل مباشرة (القواعد بتسمح لصاحب الحساب) وبنسنك عدّاد `unreadNotifications`.
  Future<int> markRead({List<String>? ids}) async {
    try {
      final d = await _call('markNotificationsRead', {
        if (ids != null && ids.isNotEmpty) 'ids': ids,
      });
      return (d['marked'] is num) ? (d['marked'] as num).toInt() : 0;
    } catch (_) {
      return _markReadLocally(ids: ids);
    }
  }

  Future<int> _markReadLocally({List<String>? ids}) async {
    final c = _col();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (c == null || uid == null) return 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    var marked = 0;
    try {
      if (ids != null && ids.isNotEmpty) {
        final batch = FirebaseFirestore.instance.batch();
        for (final id in ids) {
          batch.update(c.doc(id), {'read': true, 'readAtMs': nowMs});
        }
        await batch.commit();
        marked = ids.length;
      } else {
        final snap = await c.where('read', isNotEqualTo: true).limit(400).get();
        if (snap.docs.isNotEmpty) {
          final batch = FirebaseFirestore.instance.batch();
          for (final doc in snap.docs) {
            batch.update(doc.reference, {'read': true, 'readAtMs': nowMs});
          }
          await batch.commit();
        }
        marked = snap.docs.length;
      }
      final left = await c.where('read', isNotEqualTo: true).limit(400).get();
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .set({'unreadNotifications': left.docs.length}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('markRead local failed: $e');
    }
    return marked;
  }

  Future<int> unreadCount() async {
    try {
      final d = await _call('getUnreadNotificationCount');
      return (d['count'] is num) ? (d['count'] as num).toInt() : 0;
    } catch (_) {
      final c = _col();
      if (c == null) return 0;
      try {
        final snap = await c.where('read', isNotEqualTo: true).limit(400).get();
        return snap.docs.length;
      } catch (_) {
        return 0;
      }
    }
  }

  /// أرشفة إشعار: يختفي من القائمة ويفضل في تبويب «المؤرشف».
  Future<void> archive(String id) async {
    final c = _col();
    if (c == null) return;
    await c.doc(id).update({
      'archived': true,
      'archivedAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// استرجاع إشعار من الأرشيف للقائمة.
  Future<void> unarchive(String id) async {
    final c = _col();
    if (c == null) return;
    await c.doc(id).update({
      'archived': false,
      'archivedAtMs': FieldValue.delete(),
    });
  }

  /// حذف إشعار من عند المستخدم فقط.
  /// لو قواعد Firestore ما زالت تمنع الحذف المباشر (delete) بنعلّمه كمحذوف
  /// فيختفي من كل القوائم عند نفس المستخدم، وبرضه ما بيتمسحش لأي حد تاني.
  Future<void> delete(String id) async {
    final c = _col();
    if (c == null) return;
    try {
      await c.doc(id).delete();
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        await c.doc(id).update({
          'deleted': true,
          'deletedAtMs': DateTime.now().millisecondsSinceEpoch,
        });
        return;
      }
      rethrow;
    }
  }
}
