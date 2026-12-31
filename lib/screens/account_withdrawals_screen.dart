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
          // A-09: طلبات السحب مقسّمة بالحالة (معلقة / تم الصرف / مرفوضة) مع سبب الرفض
          // والحساب البنكي المقنّع (آخر ٤ أرقام) في كل سطر.
          const sections = <({String title, List<String> statuses})>[
            (title: 'معلقة', statuses: ['محجوز', 'pending', 'معلقة']),
            (title: 'تم الصرف', statuses: ['مدفوع', 'paid', 'مصروف']),
            (title: 'مرفوضة', statuses: ['مرفوض', 'rejected']),
          ];
          final known = sections.expand((e) => e.statuses).toSet();
          final groups = <({String title, List<LedgerRow> rows})>[];
          for (final sec in sections) {
            final list = rows.where((r) => sec.statuses.contains(r.status)).toList();
            if (list.isNotEmpty) groups.add((title: sec.title, rows: list));
          }
          final other = rows.where((r) => !known.contains(r.status)).toList();
          if (other.isNotEmpty) groups.add((title: 'أخرى', rows: other));
          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              for (final g in groups) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8, top: 4),
                  child: Text('${g.title} (${g.rows.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                ),
                for (final r in g.rows)
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: LedgerCard(row: r)),
              ],
            ],
          );
        },
      ),
    );
  }
}
