import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/api_functions.dart';
import '../services/device_change_service.dart';
import '../services/device_fingerprint.dart';

class DeviceLockedScreen extends StatefulWidget {
  const DeviceLockedScreen({super.key, this.boundDevice});
  final Map<String, dynamic>? boundDevice;

  @override
  State<DeviceLockedScreen> createState() => _DeviceLockedScreenState();
}

class _DeviceLockedScreenState extends State<DeviceLockedScreen> {
  Map<String, dynamic>? _device;
  Map<String, dynamic>? _request;
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _device = widget.boundDevice;
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final data = await DeviceChangeService.status();
      if (!mounted) return;
      setState(() {
        final device = data['device'];
        if (device is Map<String, dynamic>) _device = device;
        final request = data['changeRequest'];
        _request = request is Map<String, dynamic> ? request : null;
        _error = false;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _goBack() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) context.go('/login');
  }

  Future<void> _check() async {
    try {
      await HttpsCallable('getDeletionStatus').call<Map<String, dynamic>>();
      if (mounted) context.go('/home');
    } catch (_) {
      if (mounted) await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = _device;
    final pending = _request?['status'] == 'pending';
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(title: const Text('الحساب مربوط بجهاز تاني'), automaticallyImplyLeading: false),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Icon(Icons.phonelink_lock, size: 56),
          const SizedBox(height: 12),
          Text(device == null
              ? 'حسابك مربوط بجهاز تاني. مش مسموح يفتح على الجهاز ده قبل ما يتغيّر الجهاز المسجل.'
              : 'حسابك مربوط بـ ${device['label']} من يوم ${DeviceChangeService.date(device['boundAt'])}. مش مسموح يفتح على الجهاز ده قبل ما يتغيّر الجهاز المسجل.'),
          const SizedBox(height: 12),
          if (_loading) const LinearProgressIndicator(),
          if (_error) const Text('تعذر تحميل حالة طلب تغيير الجهاز.'),
          if (pending)
            Text('طلبك لتغيير الجهاز قيد المراجعة من يوم ${DeviceChangeService.date(_request?['createdAt'])}. هنبلغك أول ما يتراجع.'),
          if (_request != null) DeviceRequestStatus(request: _request!),
          if (!_loading && !pending)
            FilledButton(
              onPressed: () async {
                await context.push('/device-change', extra: device);
                if (mounted) await _refresh();
              },
              child: const Text('قدّم طلب تغيير الجهاز'),
            ),
          TextButton(onPressed: _goBack, child: const Text('رجوع')),
          if (_request?['status'] == 'approved')
            TextButton(onPressed: _check, child: const Text('تحقق الآن')),
        ]),
      ),
    );
  }
}

class DeviceChangeScreen extends StatefulWidget {
  const DeviceChangeScreen({super.key, this.boundDevice});
  final Map<String, dynamic>? boundDevice;

  @override
  State<DeviceChangeScreen> createState() => _DeviceChangeScreenState();
}

class _DeviceChangeScreenState extends State<DeviceChangeScreen> {
  final _reason = TextEditingController();
  final _fingerprint = DeviceFingerprint.get();
  bool _busy = false;
  bool _sent = false;
  String? _message;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() { _message = null; _busy = true; });
    try {
      final data = await DeviceChangeService.submit(_reason.text.trim());
      if (!mounted) return;
      setState(() {
        if (data['error'] == 'CHANGE_LIMIT') {
          final last = DeviceChangeService.date(data['lastChangedAt']);
          _message = 'مش مسموح بتغيير الجهاز غير مرة كل ٦٠ يوم. آخر تغيير كان يوم $last. كلّم الدعم لو عندك ظرف خاص.';
        } else if (data['ok'] == true) {
          _sent = true;
          _message = 'طلبك وصل. هنبلغك أول ما يتراجع.';
        }
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'تعذر إرسال الطلب. حاول تاني.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.boundDevice;
    return Scaffold(
      appBar: AppBar(title: const Text('طلب تغيير الجهاز')),
      body: FutureBuilder<({String fingerprint, String label, String platform, String os})>(
        future: _fingerprint,
        builder: (context, snapshot) => ListView(padding: const EdgeInsets.all(20), children: [
          ListTile(title: const Text('الجهاز الحالي'), subtitle: Text(d == null
              ? 'مفيش جهاز مربوط'
              : '${d['label']} \u2014 مربوط من ${DeviceChangeService.date(d['boundAt'])}')),
          ListTile(title: const Text('الجهاز الجديد'), subtitle: Text(snapshot.data?.label ?? 'جاري التحميل...')),
          TextField(controller: _reason, enabled: !_busy && !_sent, maxLines: 3, maxLength: 500,
              decoration: const InputDecoration(labelText: 'سبب التغيير (اختياري)', hintText: 'مثال: غيرت الموبايل، أو صفّرت الجهاز.')),
          const Text('الطلب بيتراجع من فريق فهمت. بعد الموافقة الحساب بيتفتح على الجهاز الجديد وبيتقفل على القديم، وتغيير واحد مسموح كل ٦٠ يوم.'),
          const SizedBox(height: 12),
          if (_message != null) Text(_message!),
          if (_busy) const LinearProgressIndicator(),
          if (!_sent)
            FilledButton(onPressed: _busy || snapshot.data?.fingerprint.isNotEmpty != true ? null : _send, child: const Text('إرسال الطلب')),
        ]),
      ),
    );
  }
}

class DeviceRequestStatus extends StatelessWidget {
  const DeviceRequestStatus({super.key, required this.request});
  final Map<String, dynamic> request;
  @override
  Widget build(BuildContext context) {
    final (title, message) = switch (request['status']) {
      'pending' => ('طلبك قيد المراجعة', 'مش هتقدر تفتح الحساب على الجهاز الجديد قبل الموافقة.'),
      'approved' => ('تم تغيير الجهاز', 'الحساب بقى مربوط بـ ${request['newDeviceLabel']}. افتح التطبيق من الجهاز الجديد.'),
      'rejected' => ('طلب تغيير الجهاز مرفوض', [
        if (request['reviewNote'] != null) '${request['reviewNote']}',
        if (request['nextAllowedAt'] != null) 'تقدر تبعت طلب جديد بعد ${DeviceChangeService.date(request['nextAllowedAt'])}.',
      ].join('\n')),
      'expired' => ('الطلب انتهت صلاحيته', 'الطلب القديم اتقفل بعد ١٠ أيام من غير مراجعة. ابعت طلب جديد لو لسه محتاج.'),
      _ => ('', ''),
    };
    if (title.isEmpty) return const SizedBox.shrink();
    return Card(child: ListTile(title: Text(title), subtitle: Text(message)));
  }
}
