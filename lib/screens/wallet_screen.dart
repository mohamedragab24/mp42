import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/wallet_service.dart';
import '../theme/app_theme.dart';

/// محفظة المستخدم: الرصيد المتاح وسجل الحركات — نفس أرقام ومصدر صفحة المحفظة على المنصة.
class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  final _service = WalletService();
  bool _loading = true;
  double _balance = 0;
  List<WalletTx> _txs = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final data = await _service.load(uid);
      if (!mounted) return;
      setState(() {
        _balance = data.balance;
        _txs = data.txs;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _money(double v) {
    final rounded = (v * 100).roundToDouble() / 100;
    return rounded == rounded.roundToDouble() ? rounded.toStringAsFixed(0) : rounded.toStringAsFixed(2);
  }

  static String _date(DateTime? d) {
    if (d == null) return '—';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('محفظتي')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  _balanceCard(),
                  const SizedBox(height: 10),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'الرصيد بيتحدّث بعد كل عملية شراء أو إيداع، وبيتنزل منه تمن الكورس لما تشتري من التطبيق.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.6),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Icon(Icons.receipt_long_outlined, size: 20, color: AppColors.primaryDark),
                      const SizedBox(width: 8),
                      Text('سجل المعاملات', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_txs.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(color: AppColors.paperDim, borderRadius: BorderRadius.circular(16)),
                      child: const Text('لا توجد معاملات على المحفظة لحد الآن.', style: TextStyle(color: AppColors.muted)),
                    )
                  else
                    for (final tx in _txs) _txTile(tx),
                ],
              ),
      ),
    );
  }

  Widget _balanceCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primaryDark, AppColors.primary], begin: Alignment.topRight, end: Alignment.bottomLeft),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('الرصيد المتاح', style: TextStyle(color: Color(0xFFDDF1FB), fontWeight: FontWeight.w800, fontSize: 14)),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(_money(_balance), style: const TextStyle(color: AppColors.white, fontWeight: FontWeight.w900, fontSize: 40, height: 1.1)),
              const SizedBox(width: 8),
              const Text('ج.م', style: TextStyle(color: Color(0xFFDDF1FB), fontWeight: FontWeight.w800, fontSize: 16)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _txTile(WalletTx tx) {
    final positive = tx.isCredit;
    final color = tx.isRejected ? AppColors.muted : (positive ? const Color(0xFF1B9E5A) : AppColors.coral);
    final sign = positive ? '+' : '−';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.line)),
      child: Row(
        children: [
          Icon(positive ? Icons.south_west : Icons.north_east, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tx.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                const SizedBox(height: 2),
                Text(
                  '${_date(tx.at)} · ${tx.statusLabel}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('$sign${_money(tx.amount)} ج.م', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: color)),
              if (tx.isPending)
                const Text('قيد الانتظار', style: TextStyle(fontSize: 10.5, color: AppColors.accent, fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }
}
