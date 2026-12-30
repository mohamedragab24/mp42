import '../../services/desktop_payments_service.dart';
import 'package:go_router/go_router.dart';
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

  /// بيانات المجموعة وصفة المستخدم (المالك بس يشوف «حذف وإنهاء المجموعة»).
  Map<String, dynamic>? _group;
  bool _isOwner = false;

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
      final group = (sub['group'] as Map?)?.cast<String, dynamic>();
      final role = (sub['role'] ?? group?['role'] ?? '').toString();
      setState(() {
        _sub = sub;
        _plans = plans;
        _group = group ?? _sub?['group'] as Map<String, dynamic>?;
        _isOwner = sub['isOwner'] == true || role == 'owner' || role == 'admin';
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
    // خيارين: بطاقة (باي موب) أو رصيد المحفظة.
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اشتراك المجموعة'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FilledButton(onPressed: () => Navigator.pop(ctx, 'card'), child: const Text('الدفع بالبطاقة (باي موب)')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => Navigator.pop(ctx, 'balance'), child: const Text('الدفع من رصيد المحفظة')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('إلغاء'))],
      ),
    );
    if (choice == null) return;
    if (choice == 'card') {
      await context.push(
        '/desktop-checkout?kind=group_plan&id=${widget.groupId}'
        '&title=${Uri.encodeQueryComponent('اشتراك المجموعة')}',
      );
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      await DesktopPaymentsService.instance.payFromWallet(
        service: 'group_plan',
        refId: widget.groupId,
        meta: {'planId': _planId},
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = 'تم تفعيل الاشتراك من رصيد المحفظة.';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _msg = 'تعذّر الاشتراك من الرصيد: $e';
        });
      }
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
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 50,
                      child: FilledButton(
                        onPressed: _busy ? null : _subscribe,
                        child: _busy
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('جدّد الاشتراك'),
                      ),
                    ),
                    if (_msg != null) ...[
                      const SizedBox(height: 12),
                      Text(_msg!, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                    // SHR-42: مفيش إلغاء تجديد ولا خصم تلقائي — البديل حذف وإنهاء
                    // المجموعة، للمالك بس، بتأكيد مزدوج.
                    if (_isOwner) ...[
                      const Divider(height: 28),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          key: const ValueKey('desktop-group-delete-group'),
                          onPressed: _busy ? null : _deleteGroup,
                          icon: const Icon(Icons.delete_forever_outlined, color: Colors.red),
                          label: const Text('حذف وإنهاء المجموعة',
                              style: TextStyle(color: Colors.red, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ],
                ),
    );
  }


  /// SHR-42: حذف المجموعة نهائيًا بتأكيد مزدوج (رسالة + كتابة اسم المجموعة).
  Future<void> _deleteGroup() async {
    final name = (_group?['name'] ?? '').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('desktop-delete-group-first'),
        title: const Text('حذف وإنهاء المجموعة'),
        content: const Text('سيتم حذف المجموعة وكل محتواها وطلابها وتسجيلها نهائيًا — هل تريد المتابعة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('متابعة')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final ctrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('desktop-delete-group-second'),
        title: const Text('تأكيد أخير'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('اكتب اسم المجموعة «$name» للتأكيد:'),
          const SizedBox(height: 10),
          TextField(controller: ctrl),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('حذف نهائي')),
        ],
      ),
    );
    final typed = ctrl.text.trim();
    ctrl.dispose();
    if (confirmed != true) return;
    if (name.isNotEmpty && typed != name) {
      if (mounted) setState(() => _msg = 'الاسم مش مطابق — مفيش حذف.');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      await _api.call('deleteGroup', {'groupId': widget.groupId});
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = 'اتحذفت المجموعة.';
      });
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _msg = 'تعذّر حذف المجموعة: $e';
        });
      }
    }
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
