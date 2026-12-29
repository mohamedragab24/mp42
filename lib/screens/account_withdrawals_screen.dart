import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/ledger_service.dart';
import '../theme/app_theme.dart';
import 'account_payments_screen.dart' show LedgerCard;

/// AND-19: «عمليات السحب الخاصة بي» — كل طلب سحب بحالته (معلقة / موافق عليها /
/// تم الصرف / مرفوضة) وتاريخ الطلب وتاريخ الصرف والحساب البنكي وسبب الرفض.
class AccountWithdrawalsScreen extends StatefulWidget {
  const AccountWithdrawalsScreen({super.key});

  @override
  State<AccountWithdrawalsScreen> createState() => _AccountWithdrawalsScreenState();
}

class _AccountWithdrawalsScreenState extends State<AccountWithdrawalsScreen> {
  late Future<List<LedgerRow>> _rows = LedgerService.instance.withdrawals();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('عمليات السحب'),
        actions: [
          IconButton(
            tooltip: 'مدفوعاتي ومستحقاتي',
            onPressed: () => context.push('/account/payments'),
            icon: const Icon(Icons.receipt_long_outlined),
          ),
          IconButton(
            onPressed: () => setState(() => _rows = LedgerService.instance.withdrawals()),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<LedgerRow>>(
        future: _rows,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snap.data ?? const <LedgerRow>[];
          if (rows.isEmpty) {
            return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('مفيش طلبات سحب على حسابك', textAlign: TextAlign.center)));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) => LedgerCard(row: rows[i]),
          );
        },
      ),
    );
  }
}
