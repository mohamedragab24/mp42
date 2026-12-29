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
  /// AND-07: مجاميع السيرفر (getMyEarnings) لما تكون متاحة.
  Future<Map<String, dynamic>> _totals = LedgerService.instance.earningsTotals();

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
            _LedgerList(future: _earnings, empty: 'مفيش مستحقات على حسابك', totals: true),
          ],
        ),
      ),
    );
  }
}

class _LedgerList extends StatelessWidget {
  final Future<List<LedgerRow>> future;
  final String empty;
  final bool totals;
  const _LedgerList({required this.future, required this.empty, this.totals = false});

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
        // AND-07: «محجوز» و«متاح» ظاهرين كأرقام من السيرفر (حالات getMyLedger).
        final held = rows.where((r) => r.status == 'محجوز').fold<num>(0, (a, r) => a + r.amount);
        final available = rows.where((r) => r.status == 'متاح').fold<num>(0, (a, r) => a + r.amount);
        return ListView.separated(
          padding: const EdgeInsets.all(14),
          itemCount: rows.length + (totals ? 1 : 0),
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            if (totals && i == 0) {
              String money(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.accentLight, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('متاح', style: TextStyle(fontWeight: FontWeight.w800)),
                    Text('${money(available)} جنيه', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  ])),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('محجوز', style: TextStyle(fontWeight: FontWeight.w800)),
                    Text('${money(held)} جنيه', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  ])),
                ]),
              );
            }
            return LedgerCard(row: rows[i - (totals ? 1 : 0)]);
          },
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
      if (row.account.isNotEmpty) 'الحساب: ${row.account}',
      if (row.note.isNotEmpty) 'ملاحظة: ${row.note}',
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
