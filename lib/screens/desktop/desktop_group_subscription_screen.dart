import 'package:flutter/material.dart';

import '../../services/desktop_api_service.dart';
import '../../services/desktop_receipt_service.dart';
import '../../services/payment_receipt_service.dart';
import '../../theme/app_theme.dart';

/// اشتراك المجموعة على ويندوز (W-16).
///
/// نفس دوال الموبايل: getGroupSubscription / getGroupPricing /
/// subscribeGroup (رصيد) أو createGroupSubscriptionOrder (دفع خارجي + إيصال).
class DesktopGroupSubscriptionScreen extends StatefulWidget {
  const DesktopGroupSubscriptionScreen({super.key, required this.groupId});
  final String groupId;

  @override
  State<DesktopGroupSubscriptionScreen> createState() => _DesktopGroupSubscriptionScreenState();
}

class _DesktopGroupSubscriptionScreenState extends State<DesktopGroupSubscriptionScreen> {
  final _api = DesktopApiService();
  final _phone = TextEditingController();

  Map<String, dynamic> _sub = const {};
  List<Map<String, dynamic>> _plans = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _msg;
  String _method = 'wallet';
  String _planId = '';
  PickedReceipt? _receipt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      Map<String, dynamic> sub = const {};
      List<Map<String, dynamic>> plans = const [];
      try {
        sub = await _api.call('getGroupSubscription', {'groupId': widget.groupId});
      } catch (_) {}
      try {
        final p = await _api.call('getGroupPricing', const {});
        final raw = p['plans'] ?? p['tiers'] ?? p['pricing'];
        if (raw is List) {
          plans = raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _sub = sub;
        _plans = plans;
        _planId = _planId.isNotEmpty ? _planId : (plans.isNotEmpty ? (plans.first['id'] ?? '').toString() : '');
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الاشتراك: $e';
      });
    }
  }

  num _numOf(dynamic v) => v is num ? v : num.tryParse('${v ?? 0}') ?? 0;

  Future<void> _subscribe() async {
    if (_planId.isEmpty) {
      setState(() => _msg = 'اختار شريحة الأول');
      return;
    }
    if (_method == 'external' && (_phone.text.trim().length < 8 || _receipt == null)) {
      setState(() => _msg = 'اكتب رقم الحساب وارفع صورة الإيصال');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      if (_method == 'wallet') {
        await _api.call('subscribeGroup', {'groupId': widget.groupId, 'planId': _planId});
        if (!mounted) return;
        setState(() {
          _busy = false;
          _msg = 'تم تفعيل الاشتراك من رصيد المحفظة.';
        });
      } else {
        final r = await _api.call('createGroupSubscriptionOrder', {
          'groupId': widget.groupId,
          'planId': _planId,
          'paymentMethod': 'external',
          'phone': _phone.text.trim(),
        });
        final pid = (r['paymentId'] ?? r['id'] ?? r['orderId'] ?? '').toString();
        if (pid.isNotEmpty && _receipt != null) {
          final up = await DesktopReceiptService.instance.upload(pid, _receipt!);
          if (!mounted) return;
          setState(() {
            _busy = false;
            _msg = up.display.isNotEmpty ? up.display : 'تم رفع الإيصال، الطلب قيد المراجعة.';
          });
        } else {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _msg = r['pending'] == true ? 'اتعمل طلب اشتراك ومستني تأكيد الدفع.' : 'تم إنشاء الطلب.';
          });
        }
      }
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = e is DesktopApiException ? e.message : 'تعذّر تنفيذ الاشتراك: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final planName = (_sub['planName'] ?? _sub['plan'] ?? _sub['tier'] ?? '').toString();
    final sessionsUsed = _numOf(_sub['sessionsUsed']);
    final sessionsLimit = _numOf(_sub['sessionsLimit'] ?? _sub['sessionsIncluded']);
    final minutesUsed = _numOf(_sub['minutesUsed']);
    final minutesLimit = _numOf(_sub['minutesLimit'] ?? _sub['minutesIncluded']);

    return Scaffold(
      appBar: AppBar(title: const Text('اشتراك المجموعة'), centerTitle: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 10),
                    FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                  ]),
                )
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('الخطة الحالية: ${planName.isEmpty ? 'مفيش اشتراك' : planName}',
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                          const SizedBox(height: 10),
                          _usage('الجلسات', sessionsUsed, sessionsLimit),
                          const SizedBox(height: 8),
                          _usage('الدقائق', minutesUsed, minutesLimit),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text('الشرائح المتاحة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    const SizedBox(height: 8),
                    if (_plans.isEmpty)
                      const Text('مفيش شرائح متاحة دلوقتي.', style: TextStyle(color: AppColors.muted))
                    else
                      ..._plans.map((p) {
                        final id = (p['id'] ?? '').toString();
                        final name = (p['name'] ?? p['title'] ?? id).toString();
                        final price = _numOf(p['price']);
                        return RadioListTile<String>(
                          value: id,
                          groupValue: _planId,
                          onChanged: (v) => setState(() => _planId = v ?? ''),
                          title: Text(name),
                          subtitle: Text('${price.toStringAsFixed(price % 1 == 0 ? 0 : 2)} ج.م'),
                        );
                      }),
                    const Divider(height: 28),
                    RadioListTile<String>(
                      value: 'wallet',
                      groupValue: _method,
                      onChanged: (v) => setState(() => _method = v ?? 'wallet'),
                      title: const Text('رصيد المحفظة'),
                    ),
                    RadioListTile<String>(
                      value: 'external',
                      groupValue: _method,
                      onChanged: (v) => setState(() => _method = v ?? 'external'),
                      title: const Text('دفع خارجي (تحويل + إيصال)'),
                    ),
                    if (_method == 'external') ...[
                      TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'رقم الحساب/الهاتف اللي دفعت منه'),
                      ),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: Text(_receipt == null ? 'مفيش إيصال مرفوع' : _receipt!.name)),
                        TextButton(
                          onPressed: () async {
                            try {
                              final r = await DesktopReceiptService.instance.pick();
                              if (r != null && mounted) setState(() => _receipt = r);
                            } catch (e) {
                              if (mounted) setState(() => _msg = '$e');
                            }
                          },
                          child: const Text('اختار صورة الإيصال'),
                        ),
                      ]),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 50,
                      child: FilledButton(
                        onPressed: _busy ? null : _subscribe,
                        child: _busy
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('اشترك'),
                      ),
                    ),
                    if (_msg != null) ...[
                      const SizedBox(height: 12),
                      Text(_msg!, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
    );
  }

  Widget _usage(String label, num used, num limit) {
    final frac = limit > 0 ? (used / limit).clamp(0.0, 1.0).toDouble() : 0.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$label: ${used.toStringAsFixed(0)}${limit > 0 ? ' من ${limit.toStringAsFixed(0)}' : ''}',
          style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: LinearProgressIndicator(value: limit > 0 ? frac : null, minHeight: 8),
      ),
    ]);
  }
}
