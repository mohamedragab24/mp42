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

/// «مستردة» في دفتر المدفوعات: الحالة اللي السيرفر بيرجّعها بعد الاسترداد.
bool _isRefunded(String status) => status == 'refunded' || status == 'refund_due';

/// «مصروفة» في دفتر المستحقات.
bool _isPaidOut(String status) => status == 'paid' || status == 'settled' || status == 'paid_out';

double _sumOf(List<_LedgerRow> rows) =>
    rows.fold<double>(0, (a, r) => a + r.amount);

String _money(double v) => '${v.toStringAsFixed(2)} ج.م';

/// رأس مجموعة في الدفتر: الاسم + العدد + إجمالي المجموعة.
Widget _groupHeader(String title, List<_LedgerRow> rows) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        const SizedBox(width: 8),
        Text('(${rows.length})', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
        const Spacer(),
        Text(_money(_sumOf(rows)), style: const TextStyle(fontWeight: FontWeight.w900)),
      ],
    ),
  );
}

Widget _groupEmpty(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(text, style: const TextStyle(color: AppColors.muted)),
    );

/// خانة في ملخّص الدفتر (اسم الحالة + الرقم).
Widget _summaryCell(String label, double value) {
  return Column(
    children: [
      Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
      const SizedBox(height: 4),
      Text(_money(value), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
    ],
  );
}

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
  // القرار: كل عملية دفع لازم تبان في واحدة من التلاتة — معلقة / خالصة / مستردة.
  List<_LedgerRow> _pending = const [];
  List<_LedgerRow> _settled = const [];
  List<_LedgerRow> _refunded = const [];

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
      final raw = d['payments'];
      // getMyLedgers بيرجّع {payments:{settled,pending,refunded}}؛ لو الشكل مختلف
      // بنصنّف بالحالة بدل ما نضيّع أي عملية.
      final bucketed = raw is Map &&
          (raw['pending'] is List || raw['settled'] is List || raw['refunded'] is List);
      late List<_LedgerRow> pending;
      late List<_LedgerRow> settled;
      late List<_LedgerRow> refunded;
      if (bucketed) {
        pending = _rowsOf(raw['pending'], defaultStatus: 'pending');
        settled = _rowsOf(raw['settled'], defaultStatus: 'settled');
        refunded = _rowsOf(raw['refunded'], defaultStatus: 'refunded');
      } else {
        final all = _ledgerList(raw);
        pending = all.where((r) => _isOpen(r.status)).toList();
        refunded = all.where((r) => _isRefunded(r.status)).toList();
        settled = all
            .where((r) => !_isOpen(r.status) && !_isRefunded(r.status))
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _pending = pending;
        _settled = settled;
        _refunded = refunded;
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
        title: const Text('مدفوعاتي'),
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
            // ملخّص التلاتة مرة واحدة: معلقة / خالصة / مستردة.
            Card(
              key: const ValueKey('desktop-payments-summary'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                child: Row(
                  children: [
                    Expanded(child: _summaryCell('معلقة', _sumOf(_pending))),
                    Expanded(child: _summaryCell('خالصة', _sumOf(_settled))),
                    Expanded(child: _summaryCell('مستردة', _sumOf(_refunded))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _groupHeader('معلقة', _pending),
            if (_pending.isEmpty) _groupEmpty('مفيش عمليات معلقة.'),
            ..._pending.map(_ledgerTile),
            const SizedBox(height: 18),
            _groupHeader('خالصة', _settled),
            if (_settled.isEmpty) _groupEmpty('مفيش عمليات دفع خالصة لسه.'),
            ..._settled.map(_ledgerTile),
            const SizedBox(height: 18),
            _groupHeader('مستردة', _refunded),
            if (_refunded.isEmpty) _groupEmpty('مفيش عمليات مستردة.'),
            ..._refunded.map(_ledgerTile),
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
  // «مستحقاتي»: محجوزة / متاحة / مصروفة — من getMyLedgers.earnings.
  List<_LedgerRow> _reserved = const [];
  List<_LedgerRow> _availableRows = const [];
  List<_LedgerRow> _paidOut = const [];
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
      final rows = withdrawals is List ? _ledgerList(withdrawals) : const <_LedgerRow>[];

      // المستحقات: getMyLedgers.earnings = {pending (محجوز), available (متاح), settled (مصروف)}.
      final rawEarnings = d['earnings'];
      final bucketed = rawEarnings is Map &&
          (rawEarnings['pending'] is List ||
              rawEarnings['available'] is List ||
              rawEarnings['settled'] is List);
      late List<_LedgerRow> reserved;
      late List<_LedgerRow> availableRows;
      late List<_LedgerRow> paidRows;
      if (bucketed) {
        reserved = _rowsOf(rawEarnings['pending'], defaultStatus: 'pending');
        availableRows = _rowsOf(rawEarnings['available'], defaultStatus: 'available');
        paidRows = _rowsOf(rawEarnings['settled'], defaultStatus: 'paid');
      } else {
        final all = _ledgerList(rawEarnings);
        reserved = all.where((r) => _isOpen(r.status)).toList();
        availableRows = all.where((r) => r.status == 'available').toList();
        paidRows = all.where((r) => _isPaidOut(r.status)).toList();
      }

      // رقم «المتاح للسحب» من السيرفر (getMyEarnings) لأنه الأدق، ومجاميع
      // العرض من سطور الدفتر نفسها.
      var available = _sumOf(availableRows);
      try {
        final e = await DesktopActionsService.instance.call('getMyEarnings');
        final a = e['available'];
        if (a is num && a.toDouble() > 0) available = a.toDouble();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _payouts = rows;
        _reserved = reserved;
        _availableRows = availableRows;
        _paidOut = paidRows;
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
        title: const Text('مستحقاتي'),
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
                  const Icon(Icons.account_balance_outlined, color: AppColors.primaryDark),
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
            // «مستحقاتي» مقسّمة: محجوزة / متاحة / مصروفة.
            Card(
              key: const ValueKey('desktop-earnings-summary'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                child: Row(
                  children: [
                    Expanded(child: _summaryCell('محجوزة', _sumOf(_reserved))),
                    Expanded(
                      child: _summaryCell(
                        'متاحة',
                        _sumOf(_availableRows) > 0 ? _sumOf(_availableRows) : _available,
                      ),
                    ),
                    Expanded(child: _summaryCell('مصروفة', _sumOf(_paidOut))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _groupHeader('محجوزة', _reserved),
            if (_reserved.isEmpty) _groupEmpty('مفيش مستحقات محجوزة.'),
            ..._reserved.map(_ledgerTile),
            const SizedBox(height: 18),
            _groupHeader('متاحة', _availableRows),
            if (_availableRows.isEmpty) _groupEmpty('مفيش مستحقات متاحة.'),
            ..._availableRows.map(_ledgerTile),
            const SizedBox(height: 18),
            _groupHeader('مصروفة', _paidOut),
            if (_paidOut.isEmpty) _groupEmpty('مفيش مستحقات مصروفة.'),
            ..._paidOut.map(_ledgerTile),
            const SizedBox(height: 22),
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
