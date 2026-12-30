// شاشات سطح المكتب للحساب: تغيير كلمة السر، حذف الحساب، الدعم، وتبديل الوضع.
// كلها بدوال السيرفر أو Identity Toolkit REST — مفيش Firebase SDK على ويندوز.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../services/auth_state.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

/// تغيير كلمة السر على سطح المكتب: Identity Toolkit accounts:update بالتوكن الحالي.
class DesktopChangePasswordScreen extends StatefulWidget {
  const DesktopChangePasswordScreen({super.key});
  @override
  State<DesktopChangePasswordScreen> createState() => _DesktopChangePasswordScreenState();
}

class _DesktopChangePasswordScreenState extends State<DesktopChangePasswordScreen> {
  static const _apiKey = 'AIzaSyBJiLEz_fqnoeYgcWZXwgO-SXwI-n_HPJM';
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _msg;
  bool _ok = false;

  Future<void> _submit() async {
    final p = _pass.text;
    if (p.length < 8) {
      setState(() {
        _ok = false;
        _msg = 'كلمة السر لازم ٨ حروف على الأقل.';
      });
      return;
    }
    if (p != _confirm.text) {
      setState(() {
        _ok = false;
        _msg = 'كلمتا السر مش متطابقتين.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final token = await DesktopApiService().token();
      final res = await http.post(
        Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:update?key=$_apiKey'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'idToken': token, 'password': p, 'returnSecureToken': true}),
      );
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200) {
        setState(() {
          _ok = true;
          _msg = 'اتغيرت كلمة السر. استخدمها في الدخول الجاي.';
          _pass.clear();
          _confirm.clear();
        });
      } else {
        final err = (body['error'] as Map?)?['message']?.toString() ?? '';
        setState(() {
          _ok = false;
          _msg = err.contains('WEAK_PASSWORD') ? 'كلمة السر ضعيفة، جرّب واحدة أقوى.' : 'تعذّر تغيير كلمة السر ($err)';
        });
      }
    } catch (e) {
      setState(() {
        _ok = false;
        _msg = 'تعذّر الاتصال بالسيرفر: $e';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تغيير كلمة السر'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            key: const ValueKey('desktop-new-password'),
            controller: _pass,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'كلمة السر الجديدة', prefixIcon: Icon(Icons.lock_outline)),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('desktop-confirm-password'),
            controller: _confirm,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'تأكيد كلمة السر', prefixIcon: Icon(Icons.lock_outline)),
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const ValueKey('desktop-change-password-submit'),
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'جارٍ...' : 'تغيير كلمة السر'),
          ),
          if (_msg != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(_msg!, style: TextStyle(color: _ok ? Colors.green : Colors.red, fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );
  }
}

/// حذف الحساب على سطح المكتب: نفس دوال السيرفر اللي بيستخدمها الموبايل.
class DesktopDeleteAccountScreen extends StatefulWidget {
  const DesktopDeleteAccountScreen({super.key});
  @override
  State<DesktopDeleteAccountScreen> createState() => _DesktopDeleteAccountScreenState();
}

class _DesktopDeleteAccountScreenState extends State<DesktopDeleteAccountScreen> {
  final _api = DesktopApiService();
  String _status = '';
  bool _loading = true;
  bool _busy = false;
  String? _msg;

  /// ب-٥: الحالة بتيجي من getDeletionStatus ({status, scheduledForMs, canCancel}).
  int _scheduledForMs = 0;
  bool _canCancel = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final st = await _api.accountStatus();
      setState(() {
        _status = (st['status'] ?? 'none').toString();
        final ms = st['scheduledForMs'];
        _scheduledForMs = ms is num ? ms.toInt() : int.tryParse('${ms ?? ''}') ?? 0;
        _canCancel = st['canCancel'] != false;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _msg = 'تعذّر قراءة حالة الحساب: $e';
        _loading = false;
      });
    }
  }

  Future<void> _request() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('طلب حذف الحساب'),
        // ب-١٥: نفس نص أندرويد بالحرف (القرار المعتمد: قفل فوري).
        content: const Text(
            'هيتعمل طلب حذف لحسابك. الحساب بيتقفل فورًا، وبيتحذف نهائيًا بعد 14 يوم، وتقدر تلغي الطلب في أي وقت خلال المدة. متأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('أيوة، اطلب الحذف')),
        ],
      ),
    );
    if (ok != true) return;
    // W-42: التحقق بكود بيتم جوّه التطبيق (كان بيفتح الموقع).
    setState(() => _busy = true);
    try {
      // ب-١٥: القناة صريحة مع الطلب، والرد بيرجّع channel/sentTo اللي اتبعت عليهم.
      final sent = await _api.call('requestDeletionOtp', const {'channel': 'email'});
      if (!mounted) return;
      final channel = (sent['channel'] ?? 'email').toString();
      final to = (sent['sentTo'] ?? '').toString().trim();
      final where = channel == 'phone' ? 'رقمك' : 'إيميلك';
      setState(() => _msg = 'بعتنالك كود على $where${to.isEmpty ? '' : ' ($to)'}. اكتبه تحت لتأكيد الطلب.');
      await _askCode();
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = 'تعذّر إرسال الكود: ${e is DesktopApiException ? e.message : e}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// خانة الكود: بنأكد الطلب بـconfirmDeletionRequest.
  Future<void> _askCode() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('كود تأكيد حذف الحساب'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'الكود'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('تأكيد')),
        ],
      ),
    );
    ctrl.dispose();
    if (code == null || code.isEmpty) return;
    setState(() => _busy = true);
    try {
      final done = await _api.call('confirmDeletionRequest', {'code': code});
      if (!mounted) return;
      // ب-٤: الرقم من رد السيرفر (scheduledForMs) مش مكتوب في التطبيق.
      final days = _daysUntil(done['scheduledForMs']);
      setState(() => _msg =
          'الحساب اتقفل، وهيتحذف نهائيًا بعد $days يوم. تقدر تلغي الطلب من هنا في أي وقت قبل الميعاد.');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = 'تعذّر تأكيد الطلب: ${e is DesktopApiException ? e.message : e}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// ب-٤: عدد الأيام من رد السيرفر (`scheduledForMs`) — والقيمة الافتراضية ١٤
  /// زي القرار المعتمد لو الرد مافيهوش الرقم.
  static int _daysUntil(dynamic ms) {
    final v = ms is num ? ms.toInt() : int.tryParse('${ms ?? ''}') ?? 0;
    if (v <= 0) return 14;
    final left = v - DateTime.now().millisecondsSinceEpoch;
    if (left <= 0) return 0;
    return (left / 86400000).ceil();
  }

  Future<void> _cancel() async {
    setState(() => _busy = true);
    try {
      await _api.cancelDeletion();
      setState(() => _msg = 'اتلغى طلب الحذف.');
      await _load();
    } catch (e) {
      setState(() => _msg = 'تعذّر إلغاء الطلب: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('حذف الحساب'), centerTitle: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('حالة الحساب: ${_status == 'none' ? 'نشط' : _status}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                if (_scheduledForMs > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'هيتحذف نهائيًا في ${DateTime.fromMillisecondsSinceEpoch(_scheduledForMs).toString().split(' ').first}'
                      '${_canCancel ? ' — وتقدر تلغي الطلب لحد الميعاد.' : ''}',
                      style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700),
                    ),
                  ),
                const SizedBox(height: 16),
                if (_status == 'none' || _status.isEmpty)
                  FilledButton(
                    key: const ValueKey('desktop-delete-request'),
                    onPressed: _busy ? null : _request,
                    child: const Text('طلب حذف الحساب'),
                  )
                else
                  OutlinedButton(
                    key: const ValueKey('desktop-delete-cancel'),
                    onPressed: (_busy || !_canCancel) ? null : _cancel,
                    child: const Text('إلغاء طلب الحذف'),
                  ),
                if (_msg != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_msg!)),
              ],
            ),
    );
  }
}

/// الدعم على سطح المكتب: بيفتح محادثة الدعم على الموقع.
class DesktopSupportScreen extends StatelessWidget {
  const DesktopSupportScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الدعم'), centerTitle: true),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.support_agent, size: 56, color: AppColors.primaryDark),
            const SizedBox(height: 12),
            const Text('تذاكر الدعم ومحادثاتك مع الفريق بتفتح هنا جوّه التطبيق.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            // W-42: التذاكر جوّه التطبيق (نفس شاشة الرسائل) بدل المتصفح.
            FilledButton(
              key: const ValueKey('desktop-open-support-tickets'),
              onPressed: () => context.push('/desktop-messages'),
              child: const Text('افتح تذاكر الدعم'),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('desktop-open-support-web'),
              onPressed: () => launchUrl(Uri.parse('https://www.fahemt.online/support-chat'), mode: LaunchMode.externalApplication),
              child: const Text('أو افتحها على الموقع'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// شاشة «غير متاح على سطح المكتب» بدل زرار ميت.
class DesktopUnsupportedScreen extends StatelessWidget {
  const DesktopUnsupportedScreen({super.key, this.title = 'غير متاح على سطح المكتب', this.webPath});
  final String title;
  final String? webPath;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.desktop_access_disabled, size: 56, color: AppColors.muted),
            const SizedBox(height: 12),
            const Text('الميزة دي لسه على تطبيق الموبايل والموقع.', textAlign: TextAlign.center),
            if (webPath != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => launchUrl(Uri.parse('https://www.fahemt.online$webPath'), mode: LaunchMode.externalApplication),
                child: const Text('افتحها على الموقع'),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// تبديل وضع مفهم/مستفهم على سطح المكتب (بيدور على السيرفر).
class DesktopRoleSwitch extends StatefulWidget {
  const DesktopRoleSwitch({super.key});
  @override
  State<DesktopRoleSwitch> createState() => _DesktopRoleSwitchState();
}

class _DesktopRoleSwitchState extends State<DesktopRoleSwitch> {
  String _role = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await DesktopApiService().myRole();
      if (!mounted) return;
      setState(() => _role = (r['role'] ?? '').toString());
    } catch (_) {}
  }

  Future<void> _toggle() async {
    final target = _role == 'mufhem' ? 'mustafhem' : 'mufhem';
    setState(() => _busy = true);
    try {
      await DesktopApiService().setRole(target);
      if (!mounted) return;
      setState(() {
        _role = target;
        AuthState.role.value = target;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر التبديل: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMufhem = _role == 'mufhem';
    return Card(
      key: const ValueKey('desktop-role-switch'),
      child: ListTile(
        leading: Icon(isMufhem ? Icons.school : Icons.person, color: AppColors.primaryDark),
        title: const Text('الوضع الحالي', style: TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(_role.isEmpty ? '...' : (isMufhem ? 'مُفهّم' : 'مستفهم')),
        trailing: _busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : FilledButton.tonal(
                onPressed: _toggle,
                child: Text(isMufhem ? 'تحويل لمستفهم' : 'تحويل لمفهم'),
              ),
      ),
    );
  }
}
