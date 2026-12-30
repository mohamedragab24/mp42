import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/api_functions.dart';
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
  bool _busy = false;

  /// طلب صرف من المستحقات (مش من رصيد محفظة — المحفظة اتشالت).
  Future<void> _requestPayout() async {
    final amount = TextEditingController();
    final bank = TextEditingController();
    final account = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('طلب صرف'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المبلغ (جنيه)')),
            TextField(controller: bank, decoration: const InputDecoration(labelText: 'اسم البنك')),
            TextField(controller: account, decoration: const InputDecoration(labelText: 'رقم الحساب أو IBAN')),
            const SizedBox(height: 8),
            const Text('الصرف من مستحقاتك المتاحة بس.', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('أرسل الطلب')),
        ],
      ),
    );
    final a = num.tryParse(amount.text.trim().replaceAll(',', ''));
    final b = bank.text.trim();
    final n = account.text.trim();
    amount.dispose();
    bank.dispose();
    account.dispose();
    if (ok != true || !mounted) return;
    if (a == null || a <= 0 || b.isEmpty || n.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اكتب المبلغ واسم البنك ورقم الحساب')));
      return;
    }
    setState(() => _busy = true);
    try {
      await LedgerService.instance.requestPayout(amount: a, bankName: b, accountNumber: n);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إرسال طلب الصرف — بيتابع من الإدارة.')));
        setState(() => _rows = LedgerService.instance.withdrawals());
      }
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text((e.message ?? '').trim().isEmpty ? 'تعذر إرسال الطلب (${e.code})' : e.message!.trim())),
        );
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر إرسال الطلب')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('عمليات السحب'),
        actions: [
          IconButton(
            tooltip: 'طلب صرف',
            onPressed: _busy ? null : _requestPayout,
            icon: const Icon(Icons.request_quote_outlined),
          ),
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
