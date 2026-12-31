import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/ledger_service.dart';
import '../theme/app_theme.dart';

/// AND-16 / AND-19: شاشة واحدة بتبويبين — «مدفوعاتي» (payments_ledger)
/// و«مستحقاتي» (earnings_ledger). كل سطر بيعرض الحالة والوسيلة ورقم العملية
/// والمرجع والتاريخ. مفيش رصيد محفظة ولا شحن ولا إيصال في التطبيق.
class AccountPaymentsScreen extends StatefulWidget {
  const AccountPaymentsScreen({super.key});

  @override
  State<AccountPaymentsScreen> createState() => _AccountPaymentsScreenState();
}

class _AccountPaymentsScreenState extends State<AccountPaymentsScreen> {
  late Future<List<LedgerRow>> _payments = LedgerService.instance.payments();
  late Future<List<LedgerRow>> _earnings = LedgerService.instance.earnings();

  Future<void> _reload() async {
    setState(() {
      _payments = LedgerService.instance.payments();
      _earnings = LedgerService.instance.earnings();
    });
    await Future.wait([_payments, _earnings]);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مدفوعاتي'),
          actions: [
            IconButton(
              tooltip: 'عمليات السحب الخاصة بي',
              onPressed: () => context.push('/account/withdrawals'),
              icon: const Icon(Icons.account_balance_outlined),
            ),
            IconButton(onPressed: _reload, icon: const Icon(Icons.refresh)),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'مدفوعاتي'), Tab(text: 'مستحقاتي')]),
        ),
        body: TabBarView(
          children: [
            _LedgerList(future: _payments, empty: 'مفيش عمليات دفع على حسابك'),
            _LedgerList(future: _earnings, empty: 'مفيش مستحقات على حسابك', totals: true, earnings: true),
          ],
        ),
      ),
    );
  }
}

/// A-09: قائمة الدفتر مقسّمة بأقسام واضحة بالحالة (مش قائمة مسطّحة)،
/// وكل قسم فيه مجموع مبالغه — مطابق لتقسيم محمد: معلقة/خالصة/مستردة للمدفوعات،
/// ومحجوزة/متاحة/مصروفة للمستحقات.
class _LedgerList extends StatelessWidget {
  final Future<List<LedgerRow>> future;
  final String empty;
  final bool totals;
  /// لو true دي «مستحقاتي» (تقسيم المستحقات)، وإلا «مدفوعاتي».
  final bool earnings;
  const _LedgerList({required this.future, required this.empty, this.totals = false, this.earnings = false});

  /// ترتيب الأقسام واسمها بالعربي حسب نوع الدفتر.
  List<({String title, List<String> statuses})> get _sections => earnings
      ? const [
          (title: 'محجوزة', statuses: ['محجوز', 'pending']),
          (title: 'متاحة', statuses: ['متاح', 'available']),
          (title: 'مصروفة', statuses: ['مدفوع', 'paid', 'مصروف']),
          (title: 'مرفوضة', statuses: ['مرفوض', 'rejected']),
        ]
      : const [
          (title: 'معلقة', statuses: ['محجوز', 'pending']),
          (title: 'خالصة', statuses: ['مدفوع', 'paid', 'خالص']),
          (title: 'مستردة', statuses: ['مسترد', 'refunded']),
          (title: 'مرفوضة', statuses: ['مرفوض', 'rejected']),
        ];

  static String _money(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<LedgerRow>>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data ?? const <LedgerRow>[];
        if (rows.isEmpty) {
          return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(empty, textAlign: TextAlign.center)));
        }
        // الأقسام المعروفة + أي حالة تانية متجمّعة تحت «أخرى» (مفيش سطر بيضيع).
        final known = _sections.expand((e) => e.statuses).toSet();
        final groups = <({String title, List<LedgerRow> rows})>[];
        for (final sec in _sections) {
          final list = rows.where((r) => sec.statuses.contains(r.status)).toList();
          if (list.isNotEmpty) groups.add((title: sec.title, rows: list));
        }
        final other = rows.where((r) => !known.contains(r.status)).toList();
        if (other.isNotEmpty) groups.add((title: 'أخرى', rows: other));

        final held = rows.where((r) => r.status == 'محجوز').fold<num>(0, (a, r) => a + r.amount);
        final available = rows.where((r) => r.status == 'متاح').fold<num>(0, (a, r) => a + r.amount);

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (totals)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.accentLight, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('متاح', style: TextStyle(fontWeight: FontWeight.w800)),
                    Text('${_money(available)} جنيه', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  ])),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('محجوز', style: TextStyle(fontWeight: FontWeight.w800)),
                    Text('${_money(held)} جنيه', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  ])),
                ]),
              ),
            for (final g in groups) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8, top: 4),
                child: Row(children: [
                  Text(g.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                  const SizedBox(width: 8),
                  Text('(${g.rows.length})', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  const Spacer(),
                  Text('${_money(g.rows.fold<num>(0, (a, r) => a + r.amount))} جنيه',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: AppColors.primaryDark)),
                ]),
              ),
              for (final r in g.rows)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: LedgerCard(row: r)),
            ],
          ],
        );
      },
    );
  }
}

/// كارت العملية: السطر الأول النوع والمبلغ، وتحته الحالة والوسيلة ورقم العملية
/// والمرجع والتاريخ — نفس ترتيب ويب المنصة.
class LedgerCard extends StatelessWidget {
  final LedgerRow row;
  const LedgerCard({super.key, required this.row});

  /// الحساب البنكي مقنّع (آخر ٤ أرقام بس) — زي ما محمد طلب.
  static String _maskAccount(String raw) {
    final t = raw.trim();
    if (t.length <= 4) return t;
    final last4 = t.substring(t.length - 4);
    return '**** **** $last4';
  }

  String get _amountText {
    final v = row.amount;
    final s = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
    return '$s جنيه';
  }

  @override
  Widget build(BuildContext context) {
    final details = <String>[
      if (row.status.isNotEmpty) 'الحالة: ${row.status}',
      if (row.method.isNotEmpty) 'الوسيلة: ${row.method}',
      if (row.providerRef.isNotEmpty) 'رقم العملية: ${row.providerRef}',
      if (row.reference.isNotEmpty) 'المرجع: ${row.reference}',
      if (row.date.isNotEmpty) 'التاريخ: ${row.date}',
      if (row.paidDate.isNotEmpty) 'تاريخ الصرف: ${row.paidDate}',
      if (row.account.isNotEmpty) 'الحساب: ${_maskAccount(row.account)}',
      if (row.note.isNotEmpty) '${row.status == 'مرفوض' ? 'سبب الرفض' : 'ملاحظة'}: ${row.note}',
    ];
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.accentLight)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(row.kind.isEmpty ? 'عملية' : row.kind, style: const TextStyle(fontWeight: FontWeight.w800))),
            Text(_amountText, style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.primaryDark)),
          ]),
          const SizedBox(height: 8),
          for (final line in details)
            Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(line, style: const TextStyle(fontSize: 12.5, color: AppColors.muted))),
        ]),
      ),
    );
  }
}
