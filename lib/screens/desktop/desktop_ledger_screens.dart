// ملف ٣ — DSK-13: قايمة «عمليات الدفع الخاصة بي» و«عمليات السحب الخاصة بي» على
// سطح المكتب، بنفس ترتيب تبويب «حسابي» في الموبايل والويب.
//
// المصدر: getMyLedgers للسجل ({payments: {settled, pending}, earnings: {settled, pending}})
// و requestPayout لطلب السحب. ويندوز مالوش Firebase، فالنداء عبر جسر /api/fn.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/desktop_actions_service.dart';
import '../../theme/app_theme.dart';

const Map<String, String> _statusLabels = <String, String>{
  'settled': 'خالصة',
  'paid': 'خالصة',
  'pending': 'معلقة',
  'pending_verification': 'معلقة — بتتحقق',
  'refunded': 'مستردة',
  'refund_due': 'مستردة',
  'failed': 'فاشلة',
  'rejected': 'مرفوضة',
  'approved': 'موافق عليها',
  'paid_out': 'تم الصرف',
  'available': 'متاحة',
};

const Map<String, String> _kindLabels = <String, String>{
  'course': 'كورس',
  'session': 'جلسة',
  'group': 'اشتراك مجموعة',
  'group_subscription': 'اشتراك مجموعة',
  'istifham': 'استفهام',
  'wallet_topup': 'شحن محفظة',
  'payout': 'سحب',
  'refund': 'استرداد',
  'compensation': 'تعويض',
};


/// الدفتر: `getMyLedgers` (مجموعات) والاحتياطي `getMyLedger` (مسطّح + totals).
Future<Map<String, dynamic>> _fetchLedger() async {
  try {
    return await DesktopActionsService.instance.call('getMyLedgers');
  } catch (_) {
    return await DesktopActionsService.instance.call('getMyLedger');
  }
}

class _LedgerRow {
  final String kind;
  final double amount;
  final String status;
  final String method;
  final int atMs;
  final String ref;

  const _LedgerRow({
    required this.kind,
    required this.amount,
    required this.status,
    required this.method,
    required this.atMs,
    required this.ref,
  });

  static double _num(Map m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is num) return v.toDouble();
      if (v is String) {
        final d = double.tryParse(v);
        if (d != null) return d;
      }
    }
    return 0;
  }

  static int _ms(dynamic v) {
    if (v is num) {
      if (v <= 0) return 0;
      return v < 100000000000 ? (v * 1000).round() : v.round();
    }
    if (v is String) {
      final n = int.tryParse(v);
      if (n != null && n > 0) return n < 100000000000 ? n * 1000 : n;
      final d = DateTime.tryParse(v);
      if (d != null) return d.millisecondsSinceEpoch;
    }
    return 0;
  }

  factory _LedgerRow.fromMap(Map m, {String defaultStatus = ''}) => _LedgerRow(
        kind: (m['kind'] ?? m['type'] ?? m['itemKind'] ?? '').toString(),
        amount: _num(m, const ['amount', 'total', 'netAmount', 'grossAmount']),
        status: (m['status'] ?? defaultStatus).toString(),
        method: (m['method'] ?? m['paymentMethod'] ?? m['wallet'] ?? '').toString(),
        atMs: _ms(m['atMs'] ?? m['createdAt'] ?? m['paidAt'] ?? m['date'] ?? m['ts']),
        ref: (m['ref'] ?? m['reference'] ?? m['paymentId'] ?? m['id'] ?? '').toString(),
      );

  String get kindLabel => _kindLabels[kind] ?? (kind.isEmpty ? 'عملية' : kind);
  String get statusLabel => _statusLabels[status] ?? (status.isEmpty ? '—' : status);

  String get dateLabel {
    if (atMs <= 0) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(atMs);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)}';
  }

  String get amountLabel => '${amount.toStringAsFixed(2)} ج.م';
}

List<_LedgerRow> _rowsOf(dynamic raw, {String defaultStatus = ''}) {
  if (raw is! List) return const <_LedgerRow>[];
  return raw.whereType<Map>().map((e) => _LedgerRow.fromMap(e, defaultStatus: defaultStatus)).toList();
}

/// عقد السيرفر النهائي: `getMyLedger` → `{payments:[...], earnings:[...], withdrawals:[...]}`
/// والحالات pending / available / paid / rejected / refunded. الشكل القديم
/// (`{settled, pending}`) لسه مدعوم كاحتياطي.
List<_LedgerRow> _ledgerList(dynamic raw) {
  if (raw is List) {
    return raw.whereType<Map>().map((e) => _LedgerRow.fromMap(e)).toList();
  }
  if (raw is Map) {
    return <_LedgerRow>[
      ..._rowsOf(raw['pending'], defaultStatus: 'pending'),
      ..._rowsOf(raw['settled'], defaultStatus: 'settled'),
      ..._rowsOf(raw['available'], defaultStatus: 'available'),
    ];
  }
  return const <_LedgerRow>[];
}

bool _isOpen(String status) => status == 'pending' || status == 'pending_verification';

Widget _ledgerTile(_LedgerRow row) {
  return Card(
    margin: const EdgeInsets.only(bottom: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    child: ListTile(
      leading: const Icon(Icons.receipt_long_outlined, color: AppColors.primaryDark),
      title: Text(row.kindLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text([
        row.dateLabel,
        if (row.method.isNotEmpty) row.method,
        if (row.ref.isNotEmpty) 'مرجع: ${row.ref}',
      ].join(' · ')),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(row.amountLabel, style: const TextStyle(fontWeight: FontWeight.w900)),
          Text(row.statusLabel, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
        ],
      ),
    ),
  );
}

/// DSK-13 — «عمليات الدفع الخاصة بي»: كل عملية بتفاصيلها والحالة (خالصة/معلقة/مستردة).
class DesktopAccountPaymentsScreen extends StatefulWidget {
  const DesktopAccountPaymentsScreen({super.key});

  @override
  State<DesktopAccountPaymentsScreen> createState() => _DesktopAccountPaymentsScreenState();
}

class _DesktopAccountPaymentsScreenState extends State<DesktopAccountPaymentsScreen> {
  bool _loading = true;
  String? _error;
  List<_LedgerRow> _settled = const [];
  List<_LedgerRow> _pending = const [];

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
    try {
      final d = await _fetchLedger();
      final all = _ledgerList(d['payments']);
      final pending = all.where((r) => _isOpen(r.status)).toList();
      final settled = all.where((r) => !_isOpen(r.status)).toList();
      if (!mounted) return;
      setState(() {
        _settled = settled;
        _pending = pending;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذّر تحميل عمليات الدفع: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('عمليات الدفع الخاصة بي'),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        actions: [
          IconButton(key: const ValueKey('desktop-payments-refresh'), onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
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
                OutlinedButton(onPressed: _load, child: const Text('حاول تاني')),
              ]),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (_pending.isNotEmpty) ...[
              const Text('معلقة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              const SizedBox(height: 8),
              ..._pending.map(_ledgerTile),
              const SizedBox(height: 16),
            ],
            const Text('خالصة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            const SizedBox(height: 8),
            if (_settled.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('مفيش عمليات دفع خالصة لسه.', style: TextStyle(color: AppColors.muted)),
              ),
            ..._settled.map(_ledgerTile),
          ],
        );
      }),
    );
  }
}

/// DSK-13 — «عمليات السحب الخاصة بي»: المبلغ، تاريخ الطلب، الحساب، والحالة
/// (معلقة/موافق عليها/تم الصرف/مرفوضة).
class DesktopAccountWithdrawalsScreen extends StatefulWidget {
  const DesktopAccountWithdrawalsScreen({super.key});

  @override
  State<DesktopAccountWithdrawalsScreen> createState() => _DesktopAccountWithdrawalsScreenState();
}

class _DesktopAccountWithdrawalsScreenState extends State<DesktopAccountWithdrawalsScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;
  List<_LedgerRow> _payouts = const [];
  double _available = 0;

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
    try {
      final d = await _fetchLedger();
      final withdrawals = d['withdrawals'];
      final rows = withdrawals is List ? _ledgerList(withdrawals) : _ledgerList(d['earnings']);
      var available = 0.0;
      // getMyEarnings أدق لحالة المتاح/المحتجز (SHR).
      try {
        final e = await DesktopActionsService.instance.call('getMyEarnings');
        final a = e['available'];
        if (a is num) available = a.toDouble();
      } catch (_) {}
      final rawAvailable = available > 0 ? available : (d['available'] ?? d['availableBalance']);
      if (rawAvailable is num) available = rawAvailable.toDouble();
      if (available == 0) {
        for (final r in _ledgerList(d['earnings'])) {
          if (r.status == 'available') available += r.amount;
        }
      }
      if (!mounted) return;
      setState(() {
        _payouts = rows;
        _available = available;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذّر تحميل عمليات السحب: $e';
        _loading = false;
      });
    }
  }

  Future<void> _requestPayout() async {
    final amountCtrl = TextEditingController(text: _available > 0 ? _available.toStringAsFixed(2) : '');
    final bankCtrl = TextEditingController();
    final accountCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('desktop-payout-dialog'),
        title: const Text('طلب سحب'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            key: const ValueKey('desktop-payout-amount'),
            controller: amountCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'المبلغ (ج.م)',
              helperText: 'المتاح: ${_available.toStringAsFixed(2)} ج.م',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('desktop-payout-bank'),
            controller: bankCtrl,
            decoration: const InputDecoration(labelText: 'اسم البنك'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('desktop-payout-account'),
            controller: accountCtrl,
            decoration: const InputDecoration(labelText: 'رقم الحساب أو IBAN'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('إرسال الطلب')),
        ],
      ),
    );
    final amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
    final bank = bankCtrl.text.trim();
    final account = accountCtrl.text.trim();
    amountCtrl.dispose();
    bankCtrl.dispose();
    accountCtrl.dispose();
    if (ok != true) return;
    if (amount <= 0) {
      setState(() => _notice = 'اكتب مبلغ صحيح للسحب.');
      return;
    }
    if (bank.isEmpty || account.isEmpty) {
      setState(() => _notice = 'اسم البنك ورقم الحساب/IBAN مطلوبين.');
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      // السحب من المستحقات (مش من رصيد): المبلغ + اسم البنك + الحساب/IBAN.
      await DesktopActionsService.instance.call('requestPayout', {
        'amount': amount,
        'bankName': bank,
        'accountNumber': account,
      });
      if (!mounted) return;
      setState(() => _notice = 'تم إرسال طلب السحب، وهيظهر هنا بحالة «معلقة» لحد ما الإدارة تراجعه.');
      await _load();
    } catch (e) {
      if (mounted) setState(() => _notice = 'تعذّر إرسال طلب السحب: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('عمليات السحب الخاصة بي'),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        actions: [
          IconButton(key: const ValueKey('desktop-withdrawals-refresh'), onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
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
                OutlinedButton(onPressed: _load, child: const Text('حاول تاني')),
              ]),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  const Icon(Icons.account_balance_wallet_outlined, color: AppColors.primaryDark),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('المتاح للسحب: ${_available.toStringAsFixed(2)} ج.م',
                        style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                  FilledButton(
                    key: const ValueKey('desktop-payout-request'),
                    onPressed: _busy ? null : _requestPayout,
                    child: const Text('طلب سحب'),
                  ),
                ]),
              ),
            ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_notice!, style: const TextStyle(color: AppColors.muted)),
              ),
            const SizedBox(height: 16),
            const Text('طلبات السحب', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            const SizedBox(height: 8),
            if (_payouts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('مفيش طلبات سحب لسه.', style: TextStyle(color: AppColors.muted)),
              ),
            ..._payouts.map(_ledgerTile),
          ],
        );
      }),
    );
  }
}
