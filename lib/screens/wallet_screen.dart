import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/api_functions.dart';
import '../services/ledger_service.dart';
import '../theme/app_theme.dart';

/// المحفظة على الموبايل: الرصيد وآخر الحركات، والشحن عبر بوابة الدفع (باي موب).
/// الرصيد من `getMyWallet` ولو مش متاحة بنعرض مجاميع الدفتر (getMyLedgers).
class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  bool _loading = true;
  num _balance = 0;
  String? _error;
  List<LedgerRow> _rows = const [];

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
    num balance = 0;
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('getMyWallet')
          .call<Map<String, dynamic>>({});
      final v = res.data['balance'] ?? res.data['walletBalance'] ?? (res.data['wallet'] is Map ? (res.data['wallet'] as Map)['balance'] : null);
      if (v is num) balance = v;
    } catch (_) {}
    List<LedgerRow> rows = const [];
    try {
      rows = await LedgerService.instance.payments();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _balance = balance;
      _rows = rows.take(20).toList();
      _loading = false;
    });
  }

  static String _money(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المحفظة'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: AppColors.accentLight, borderRadius: BorderRadius.circular(16)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('الرصيد الحالي', style: TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text('${_money(_balance)} جنيه', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 26)),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () async {
                          await context.push('/wallet/topup');
                          if (mounted) _load();
                        },
                        icon: const Icon(Icons.add_card_outlined),
                        label: const Text('اشحن الرصيد'),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  const Text('آخر الحركات', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 8),
                  if (_rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('مفيش حركات على المحفظة.', style: TextStyle(color: AppColors.muted)),
                    )
                  else
                    for (final r in _rows)
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.accentLight)),
                        child: ListTile(
                          dense: true,
                          title: Text(r.kind.isEmpty ? 'عملية' : r.kind, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text([r.status, r.method, r.date].where((e) => e.isNotEmpty).join(' • '),
                              style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                          trailing: Text('${_money(r.amount)} ج', style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                  if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C)))),
                ],
              ),
            ),
    );
  }
}
