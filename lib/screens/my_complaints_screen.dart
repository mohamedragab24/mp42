import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/api_functions.dart';
import '../theme/app_theme.dart';
import '../widgets/post_session_prompt.dart';

/// SHR-06 / AND-04: «شكاويّا» — المستفهم يشوف كل شكوى قدّمها بحالتها وقرار الإدارة
/// ورقمها المرجعي. البيانات من السيرفر (getMyComplaints)، ولو الدالة لسه مش موجودة
/// بنقرا مجموعة sessionComplaints (قواعد الأمان بتسمح لصاحب الشكوى بس).
class MyComplaintsScreen extends StatefulWidget {
  const MyComplaintsScreen({super.key});

  @override
  State<MyComplaintsScreen> createState() => _MyComplaintsScreenState();
}

class _MyComplaintsScreenState extends State<MyComplaintsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  static const _statusAr = {
    'open': 'قيد المراجعة',
    'pending': 'قيد المراجعة',
    'under_review': 'قيد المراجعة',
    'resolved': 'تم البت',
    'accepted': 'مقبولة',
    'rejected': 'مرفوضة',
    'refunded': 'تم الاسترداد',
  };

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
    var items = <Map<String, dynamic>>[];
    var callableOk = false;
    String callableErr = '';
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('getMyComplaints')
          .call<Map<String, dynamic>>({});
      callableOk = true;
      // السيرفر بيرجّع القايمة في واحد من المفاتيح دي — بنقرا الكل بدل ما نقع
      // على قراءة Firestore مباشرة (اللي القواعد بترفضها دلوقتي).
      final raw = res.data['rows'] ??
          res.data['items'] ??
          res.data['complaints'] ??
          res.data['list'] ??
          res.data['data'];
      if (raw is List) {
        items = raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      }
    } on FirebaseFunctionsException catch (e) {
      callableErr = (e.message ?? '').trim();
    } catch (_) {}
    // الاحتياطي بالقراءة المباشرة للمكالمة اللي فشلت بس — لو الدالة نجحت
    // والقايمة فاضية، معناها «مفيش شكاوى» مش خطأ.
    if (!callableOk) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        try {
          final snap = await FirebaseFirestore.instance
              .collection('sessionComplaints')
              .where('uid', isEqualTo: uid)
              .limit(50)
              .get();
          items = snap.docs.map((d) => <String, dynamic>{...d.data(), 'id': d.id}).toList();
        } catch (e) {
          _error = callableErr.isNotEmpty
              ? callableErr
              : 'تعذر تحميل الشكاوى. جرّب تاني بعد شوية.';
        }
      }
    }
    items.sort((a, b) {
      int ms(Map<String, dynamic> m) {
        final v = m['createdAt'] ?? m['at'] ?? m['filedAt'];
        if (v is num) return v.toInt();
        if (v is Timestamp) return v.millisecondsSinceEpoch;
        return 0;
      }

      return ms(b).compareTo(ms(a));
    });
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  String _date(Object? v) {
    DateTime? d;
    if (v is num) d = DateTime.fromMillisecondsSinceEpoch(v.toInt());
    if (v is Timestamp) d = v.toDate();
    if (v is String) d = DateTime.tryParse(v);
    if (d == null) return '';
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('شكاويّا'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error ?? 'مقدّمتش أي شكوى على جلسة.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(height: 1.6),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(14),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final m = _items[i];
                    final type = (m['type'] ?? '').toString();
                    final status = (m['status'] ?? m['state'] ?? 'open').toString();
                    final ref = (m['referenceNumber'] ?? m['reference'] ?? m['referenceNo'] ?? m['id'] ?? '').toString();
                    final decision = (m['outcome'] ?? m['decision'] ?? m['resolution'] ?? m['adminNote'] ?? m['note'] ?? '').toString();
                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.accentLight)),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(
                              child: Text(kComplaintTypes[type] ?? (type.isEmpty ? 'شكوى' : type),
                                  style: const TextStyle(fontWeight: FontWeight.w800)),
                            ),
                            Text(_statusAr[status] ?? status,
                                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.muted, fontSize: 12.5)),
                          ]),
                          const SizedBox(height: 6),
                          if (ref.isNotEmpty) Text('رقم المرجع: $ref', style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                          if (_date(m['createdAt'] ?? m['at']).isNotEmpty)
                            Text('تاريخ التقديم: ${_date(m['createdAt'] ?? m['at'])}',
                                style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                          if (decision.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('قرار الإدارة: $decision', style: const TextStyle(fontWeight: FontWeight.w700)),
                          ],
                        ]),
                      ),
                    );
                  },
                ),
    );
  }
}
