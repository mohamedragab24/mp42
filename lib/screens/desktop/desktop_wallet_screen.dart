// «المحفظة» على ويندوز: الرصيد وآخر الحركات من getMyWallet {} ->
// {balance, currency:"EGP", transactions:[{id, type, amount, note, status, createdAt, createdAtMs}]}
// (آخر ٢٠ حركة). ويندوز مالوش Firestore فالدالة دي هي المصدر الوحيد.
import 'package:flutter/material.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';
import 'desktop_wallet_topup_screen.dart';

String _typeLabel(String t) => switch (t) {
      'deposit' => 'إيداع',
      'withdrawal' => 'سحب',
      'purchase' => 'شراء كورس',
      'earning' => 'أرباح',
      'commission' => 'عمولة',
      'refund' => 'استرجاع',
      'bonus' => 'مكافأة',
      _ => t.isEmpty ? 'حركة' : t,
    };

String _statusLabel(String s) => switch (s) {
      'completed' || 'approved' || 'success' => 'مكتملة',
      'pending' => 'قيد التنفيذ',
      'rejected' || 'failed' => 'مرفوضة',
      'canceled' || 'cancelled' => 'ملغية',
      _ => s.isEmpty ? '' : s,
    };

String _date(dynamic ms, dynamic iso) {
  final v = ms is num ? ms.toInt() : int.tryParse('$ms');
  DateTime? d;
  if (v != null && v > 0) d = DateTime.fromMillisecondsSinceEpoch(v);
  if (d == null) {
    final s = (iso ?? '').toString();
    if (s.isNotEmpty) d = DateTime.tryParse(s);
  }
  if (d == null) return '';
  return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class DesktopWalletScreen extends StatefulWidget {
  const DesktopWalletScreen({super.key});

  @override
  State<DesktopWalletScreen> createState() => _DesktopWalletScreenState();
}

class _DesktopWalletScreenState extends State<DesktopWalletScreen> {
  final _actions = DesktopActionsService.instance;

  bool _loading = true;
  String? _error;
  double _balance = 0;
  String _currency = 'EGP';
  List<Map<String, dynamic>> _tx = const [];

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
      final r = await _actions.call('getMyWallet', const {});
      final b = r['balance'];
      final raw = r['transactions'] ?? const [];
      if (!mounted) return;
      setState(() {
        _balance = b is num ? b.toDouble() : double.tryParse('$b') ?? 0;
        _currency = (r['currency'] ?? 'EGP').toString();
        _tx = (raw is List ? raw : const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل المحفظة: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المحفظة'),
        centerTitle: true,
        actions: [
          IconButton(
            key: const ValueKey('wallet-refresh'),
            tooltip: 'تحديث',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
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
                FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
              ]),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            // W-17: الشحن من جوه التطبيق بدل ما نطلب من المستخدم يروح للموقع.
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: () async {
                  await Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => const DesktopWalletTopUpScreen(),
                  ));
                  _load();
                },
                icon: const Icon(Icons.add_card_outlined),
                label: const Text('اشحن الرصيد'),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              color: AppColors.primaryDark,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('رصيد المحفظة', style: TextStyle(color: AppColors.paper, fontSize: 13)),
                  const SizedBox(height: 6),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(
                      _balance.toStringAsFixed(2),
                      key: const ValueKey('wallet-balance'),
                      style: const TextStyle(
                          color: AppColors.paper, fontSize: 34, fontWeight: FontWeight.w900, height: 1),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(_currency == 'EGP' ? 'ج.م' : _currency,
                          style: const TextStyle(color: AppColors.paper, fontSize: 15)),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Text(
                    'الشحن والسحب من صفحة الويب أو تطبيق الموبايل.',
                    style: TextStyle(color: AppColors.paper.withOpacity(0.8), fontSize: 12),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 18),
            const Text('آخر الحركات', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            if (_tx.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text('مفيش حركات على المحفظة لسه.', style: TextStyle(color: AppColors.muted)),
              )
            else
              ..._tx.map((t) {
                final amount = t['amount'] is num
                    ? (t['amount'] as num).toDouble()
                    : double.tryParse('${t['amount']}') ?? 0;
                final positive = amount >= 0;
                final status = _statusLabel((t['status'] ?? '').toString());
                return Card(
                  key: ValueKey('wallet-tx-${t['id']}'),
                  elevation: 0,
                  color: AppColors.paperDim,
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: positive ? AppColors.primaryLight : Colors.red.shade50,
                      child: Icon(positive ? Icons.south_west : Icons.north_east,
                          size: 18, color: positive ? AppColors.primaryDark : Colors.red),
                    ),
                    title: Text(_typeLabel((t['type'] ?? '').toString()),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      [(t['note'] ?? '').toString(), _date(t['createdAtMs'], t['createdAt']), status]
                          .where((e) => e.isNotEmpty)
                          .join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      '${positive ? '+' : ''}${amount.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: positive ? AppColors.primaryDark : Colors.red,
                      ),
                    ),
                  ),
                );
              }),
          ],
        );
      }),
    );
  }
}
