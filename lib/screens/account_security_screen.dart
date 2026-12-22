import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../services/api_functions.dart';
import '../services/device_fingerprint.dart';
import '../theme/app_theme.dart';

class AccountSecurityScreen extends StatelessWidget {
  const AccountSecurityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const Scaffold(body: Center(child: Text('يجب تسجيل الدخول')));
    final devices = FirebaseFirestore.instance.collection('devices').where('uid', isEqualTo: user.uid).orderBy('lastSeenAt', descending: true);
    return Scaffold(
      appBar: AppBar(title: const Text('أمان الحساب والأجهزة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(child: ListTile(leading: const Icon(Icons.email_outlined), title: const Text('البريد الإلكتروني'), subtitle: Text(user.email ?? ''))),
          const SizedBox(height: 12),
          const Text('جهازي', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          const SizedBox(height: 8),
          const MyDeviceCard(),
          const SizedBox(height: 12),
          const Text('الأجهزة المسجلة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          const SizedBox(height: 8),
          StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
            stream: devices.snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return const ListTile(title: Text('تعذر تحميل الأجهزة'));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              if (snap.data!.docs.isEmpty) return const ListTile(title: Text('لا توجد أجهزة مسجلة بعد.'));
              return Column(children: snap.data!.docs.map((d) { final x=d.data(); return Card(margin: const EdgeInsets.only(bottom:8), child: ListTile(leading: const Icon(Icons.phone_android), title: Text(x['platform']?.toString() ?? 'جهاز'), subtitle: Text('آخر ظهور: ${_date(x['lastSeenAt'])}'), trailing: const Icon(Icons.check_circle_outline))); }).toList());
            },
          ),
          const SizedBox(height: 12),
          ListTile(leading: const Icon(Icons.lock_outline), title: const Text('تغيير كلمة المرور'), trailing: const Icon(Icons.chevron_left), onTap: () => context.push('/change-password')),
          const Padding(padding: EdgeInsets.all(12), child: Text('إدارة الجلسات تعتمد على رموز تسجيل الدخول المسجلة؛ يمكن إنهاء الجلسات من إعدادات الحساب عند توفر إدارة الجلسات على الخادم.', style: TextStyle(color: Colors.grey))),
        ],
      ),
    );
  }

  static String _date(dynamic value) {
    if (value is Timestamp) return value.toDate().toLocal().toString().split('.').first;
    return 'غير معروف';
  }
}

/// بند ٦.٢: قسم «جهازي» — الجهاز المسجل وتاريخ الربط وآخر ظهور، من نفس مسار الويب (/api/devices/me).
class MyDeviceCard extends StatefulWidget {
  const MyDeviceCard({super.key});
  @override
  State<MyDeviceCard> createState() => _MyDeviceCardState();
}

class _MyDeviceCardState extends State<MyDeviceCard> {
  bool _loading = true;
  Map<String, dynamic>? _device;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken();
      final res = await http.get(
        Uri.parse('${HttpsCallable.baseUrl}/api/devices/me'),
        headers: {
          if (token != null) 'Authorization': 'Bearer $token',
          ...await DeviceFingerprint.headers(),
        },
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (!mounted) return;
      setState(() {
        _device = (body is Map && body['device'] is Map) ? Map<String, dynamic>.from(body['device']) : null;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { _error = 'تعذر تحميل بيانات الجهاز'; _loading = false; });
    }
  }

  static String _day(dynamic v) {
    final s = (v ?? '').toString();
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Card(child: ListTile(title: Text('جاري تحميل بيانات الجهاز...')));
    if (_error != null) return Card(child: ListTile(leading: const Icon(Icons.error_outline), title: Text(_error!)));
    final d = _device;
    if (d == null) {
      return const Card(child: ListTile(leading: Icon(Icons.devices_other), title: Text('مفيش جهاز مربوط'), subtitle: Text('أول فتح للتطبيق بيربط الجهاز الحالي تلقائيًا.')));
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.smartphone, size: 18, color: AppColors.primaryDark),
            const SizedBox(width: 8),
            Expanded(child: Text('الجهاز المسجل: ${(d['label'] ?? 'جهاز').toString()} — مربوط من ${_day(d['boundAt'])}', style: const TextStyle(fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 6),
          Text('آخر ظهور: ${_day(d['lastSeenAt'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
        ]),
      ),
    );
  }
}
