// توثيق الحساب على ويندوز: حالة التوثيق + توثيق الموبايل بكود واتساب + رفع
// مستندات الهوية. كل حاجة عبر دوال onCall (مفيش Firestore/Firebase Auth plugin).
//   getIdentityStatus {} -> {status?, phone?, phoneVerified?, identityStatus?, ...}
//   sendPhoneOtp {phone} -> {ok, expiresInSeconds, sentTo}
//   verifyPhoneOtp {phone, code} -> {ok, verified, phone}
//   createIdentityUploadUrl {kind:"selfie"|"doc", contentType, size} -> {url, key, method, headers}
//   submitIdentityVerification {selfieKey, docKey}
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

class DesktopIdentityScreen extends StatefulWidget {
  const DesktopIdentityScreen({super.key});

  @override
  State<DesktopIdentityScreen> createState() => _DesktopIdentityScreenState();
}

class _DesktopIdentityScreenState extends State<DesktopIdentityScreen> {
  final _actions = DesktopActionsService.instance;
  final _phone = TextEditingController();
  final _code = TextEditingController();

  bool _loading = true;
  String? _error;
  Map<String, dynamic> _status = const {};
  bool _busy = false;
  String? _notice;
  String _selfieKey = '';
  String _docKey = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _actions.call('getIdentityStatus', const {});
      if (!mounted) return;
      setState(() {
        _status = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل حالة التوثيق: $e';
        _loading = false;
      });
    }
  }

  /// بيرجّع كود الخطأ من رسالة السيرفر لو موجود (OTP_WRONG ...).
  String _codeOf(Object e) {
    if (e is DesktopApiException) {
      final m = e.message;
      for (final c in const ['OTP_RATE_LIMITED', 'OTP_WRONG', 'OTP_NOT_REQUESTED', 'OTP_EXPIRED', 'OTP_TOO_MANY_ATTEMPTS', 'OTP_MAX_ATTEMPTS', 'OTP_SEND_FAILED']) {
        if (m.contains(c)) return c;
      }
      return '';
    }
    return '';
  }

  String _messageFor(Object e) {
    switch (_codeOf(e)) {
      case 'OTP_RATE_LIMITED':
        return 'بعتت كتير. جرّب تاني بعد ساعة.';
      case 'OTP_WRONG':
        return 'الكود غلط. راجعه أو اطلب كود جديد.';
      case 'OTP_EXPIRED':
        return 'الكود انتهت صلاحيته. اطلب كود جديد.';
      case 'OTP_NOT_REQUESTED':
        return 'مفيش كود مطلوب للرقم ده. اطلب كود الأول.';
      case 'OTP_TOO_MANY_ATTEMPTS':
      case 'OTP_MAX_ATTEMPTS':
        return 'جربت كتير على الكود ده. اطلب كود جديد.';
      case 'OTP_SEND_FAILED':
        return 'الرقم ده مش متاح على واتساب. تأكد من الرقم أو استخدم رقم تاني.';
    }
    return e is DesktopApiException ? e.message : 'تعذّر تنفيذ الطلب';
  }

  Future<void> _sendOtp() async {
    final phone = _phone.text.trim();
    if (phone.isEmpty) {
      setState(() => _notice = 'اكتب رقم الموبايل الأول.');
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final r = await _actions.call('sendPhoneOtp', {'phone': phone});
      if (!mounted) return;
      final to = (r['sentTo'] ?? phone).toString();
      setState(() {
        _busy = false;
        _notice = 'اتبعت كود على واتساب $to. الكود صالح ٥ دقايق.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = _messageFor(e);
      });
    }
  }

  Future<void> _verifyOtp() async {
    final phone = _phone.text.trim();
    final code = _code.text.trim();
    if (phone.isEmpty || code.isEmpty) {
      setState(() => _notice = 'اكتب الرقم والكود.');
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final r = await _actions.call('verifyPhoneOtp', {'phone': phone, 'code': code});
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = r['verified'] == true ? 'اتوثّق رقم الموبايل.' : 'اتأكد من الكود.';
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = _messageFor(e);
      });
    }
  }

  Future<void> _pickAndUpload(String kind) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == 'selfie' ? ['jpg', 'jpeg', 'png'] : ['jpg', 'jpeg', 'png', 'pdf'],
    );
    final path = picked?.files.single.path;
    if (path == null) return;
    final file = File(path);
    final size = await file.length();
    final contentType = path.toLowerCase().endsWith('.pdf')
        ? 'application/pdf'
        : (path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg');
    setState(() {
      _busy = true;
      _notice = 'بيرفع الملف...';
    });
    try {
      final r = await _actions.call('createIdentityUploadUrl', {
        'kind': kind,
        'contentType': contentType,
        'size': size,
      });
      final url = (r['url'] ?? '').toString();
      final key = (r['key'] ?? '').toString();
      if (url.isEmpty || key.isEmpty) throw Exception('السيرفر مرجّعش رابط رفع صالح.');
      final headers = <String, String>{};
      final rawHeaders = r['headers'];
      if (rawHeaders is Map) {
        rawHeaders.forEach((k, v) => headers[k.toString()] = v.toString());
      }
      headers.putIfAbsent('Content-Type', () => contentType);
      final req = http.Request((r['method'] ?? 'PUT').toString().toUpperCase(), Uri.parse(url));
      req.headers.addAll(headers);
      req.bodyBytes = await file.readAsBytes();
      final res = await http.Response.fromStream(await req.send());
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('فشل رفع الملف (${res.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        if (kind == 'selfie') {
          _selfieKey = key;
        } else {
          _docKey = key;
        }
        _busy = false;
        _notice = 'الملف اترفع.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = e is DesktopApiException ? e.message : 'تعذّر رفع الملف: $e';
      });
    }
  }

  Future<void> _submitIdentity() async {
    if (_selfieKey.isEmpty || _docKey.isEmpty) {
      setState(() => _notice = 'ارفع السيلفي ومستند الهوية الأول.');
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await _actions.call('submitIdentityVerification', {'selfieKey': _selfieKey, 'docKey': _docKey});
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = 'اتقدم طلب التوثيق. هيراجعه فريق الإدارة.';
        _selfieKey = '';
        _docKey = '';
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = e is DesktopApiException ? e.message : 'تعذّر إرسال طلب التوثيق: $e';
      });
    }
  }

  String _statusLabel(String s) => switch (s) {
        'approved' || 'verified' => 'موثّق',
        'pending' || 'under_review' => 'قيد المراجعة',
        'rejected' => 'مرفوض',
        'none' || '' => 'مش متقدّم',
        _ => s,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('توثيق الحساب'),
        centerTitle: true,
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: Builder(builder: (context) {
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
        final phone = (_status['phone'] ?? '').toString();
        final phoneVerified = _status['phoneVerified'] == true;
        final idStatus = (_status['identityStatus'] ?? _status['status'] ?? '').toString();
        return ListView(padding: const EdgeInsets.all(18), children: [
          Card(
            color: AppColors.primaryLight,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('حالة التوثيق: ${_statusLabel(idStatus)}', style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(
                  phone.isEmpty
                      ? 'مفيش رقم موبايل متسجل.'
                      : 'الموبايل: $phone ${phoneVerified ? '(موثّق)' : '(مش موثّق)'}',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          const Text('توثيق الموبايل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('identity-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'رقم الموبايل (01xxxxxxxxx)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            FilledButton(
              key: const ValueKey('identity-send-otp'),
              onPressed: _busy ? null : _sendOtp,
              child: const Text('ابعت كود واتساب'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: const ValueKey('identity-otp-code'),
                controller: _code,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'الكود', border: OutlineInputBorder(), isDense: true),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              key: const ValueKey('identity-verify-otp'),
              onPressed: _busy ? null : _verifyOtp,
              child: const Text('تأكيد'),
            ),
          ]),
          const SizedBox(height: 20),
          const Text('توثيق الهوية', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Row(children: [
            OutlinedButton.icon(
              key: const ValueKey('identity-selfie'),
              onPressed: _busy ? null : () => _pickAndUpload('selfie'),
              icon: const Icon(Icons.face_outlined),
              label: Text(_selfieKey.isEmpty ? 'ارفع سيلفي' : 'السيلفي اترفع'),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('identity-doc'),
              onPressed: _busy ? null : () => _pickAndUpload('doc'),
              icon: const Icon(Icons.badge_outlined),
              label: Text(_docKey.isEmpty ? 'ارفع مستند الهوية' : 'المستند اترفع'),
            ),
          ]),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('identity-submit'),
            onPressed: _busy ? null : _submitIdentity,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send_outlined),
            label: const Text('إرسال طلب التوثيق'),
          ),
          if (_notice != null) ...[
            const SizedBox(height: 14),
            Text(_notice!, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ]);
      }),
    );
  }
}
