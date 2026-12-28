import '../services/api_functions.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';

/// رسالة خطأ مقروءة من نداء دالة سحابية.
String _fnError(Object e) {
  if (e is FirebaseFunctionsException) {
    final m = (e.message ?? '').trim();
    return m.isEmpty ? e.code : m;
  }
  return '$e';
}

/// A-14: تبويب «الإحصائيات» على الموبايل — نفس نداء الديسكتوب
/// `adminOverviewStats` (بيرجّع خريطة أرقام/نصوص)، وبنعرضها في كروت.
class AdminStatsTab extends StatefulWidget {
  const AdminStatsTab({super.key});

  @override
  State<AdminStatsTab> createState() => _AdminStatsTabState();
}

class _AdminStatsTabState extends State<AdminStatsTab> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _stats = const {};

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
      final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('adminOverviewStats')
          .call<Map<String, dynamic>>({});
      if (!mounted) return;
      setState(() {
        _stats = r.data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _fnError(e);
        _loading = false;
      });
    }
  }

  /// أسماء عربية للمفاتيح المعروفة، وأي مفتاح جديد بيظهر باسمه بدل ما يختفي.
  static const Map<String, String> _labels = {
    'users': 'المستخدمون',
    'usersCount': 'المستخدمون',
    'totalUsers': 'المستخدمون',
    'students': 'المستفهمون',
    'mustafhems': 'المستفهمون',
    'mufhems': 'المفهّمون',
    'lecturers': 'المفهّمون',
    'courses': 'الكورسات',
    'works': 'الأعمال',
    'groups': 'المجموعات',
    'requests': 'الاستفهامات',
    'istifhams': 'الاستفهامات',
    'sessions': 'الجلسات',
    'paidSessions': 'جلسات مدفوعة',
    'revenue': 'الإيراد',
    'walletTopUps': 'طلبات شحن معلقة',
    'pendingTopUps': 'طلبات شحن معلقة',
    'complaints': 'شكاوى مفتوحة',
    'pendingContent': 'محتوى في المراجعة',
    'identityPending': 'توثيق هوية معلّق',
    'recordings': 'تسجيلات',
  };

  String _label(String key) => _labels[key] ?? key;

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _load, child: const Text('إعادة المحاولة')),
        ]),
      );
    }
    final entries = _stats.entries.where((e) => e.value is num || e.value is String).toList();
    if (entries.isEmpty) {
      return const Center(child: Text('مفيش إحصائيات متاحة.'));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final e in entries)
                Container(
                  width: (MediaQuery.of(context).size.width - 38) / 2,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${e.value}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 2),
                    Text(_label(e.key), style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                  ]),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('اسحب لأسفل للتحديث.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }
}

/// A-14: تبويب «المالية» على الموبايل — طلبات شحن المحفظة وقراراتها.
///
/// الدوال (نفس الديسكتوب): `adminListWalletTopUps {status?, limit?}` →
/// `{count, items:[{id, uid, userName, amount, status, receiptKey, receiptUrl,
/// createdAtMs, reviewedAtMs, reviewedBy, note}]}`، و
/// `adminDecideWalletTopUp {id, decision:'approve'|'reject', note?}`.
/// بنستخدم `receiptUrl` الراجع من النداء (موقّع ١٥ دقيقة) مش المحفوظ.
class AdminFinanceTab extends StatefulWidget {
  const AdminFinanceTab({super.key});

  @override
  State<AdminFinanceTab> createState() => _AdminFinanceTabState();
}

class _AdminFinanceTabState extends State<AdminFinanceTab> {
  static const _filters = <String, String>{
    '': 'الكل',
    'pending': 'معلّقة',
    'approved': 'مقبولة',
    'rejected': 'مرفوضة',
  };

  String _status = 'pending';
  int _limit = 50;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];
  int _count = 0;
  final Set<String> _busy = {};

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
      final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('adminListWalletTopUps')
          .call<Map<String, dynamic>>({
        if (_status.isNotEmpty) 'status': _status,
        'limit': _limit,
      });
      final list = (r.data['items'] ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      final c = r.data['count'];
      if (!mounted) return;
      setState(() {
        _items = list;
        _count = c is num ? c.toInt() : list.length;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _fnError(e);
        _loading = false;
      });
    }
  }

  Future<void> _decide(Map<String, dynamic> item, bool approve) async {
    final id = (item['id'] ?? '').toString();
    if (id.isEmpty) return;
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(approve ? 'قبول طلب الشحن' : 'رفض طلب الشحن'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${item['userName'] ?? item['uid'] ?? ''} • ${item['amount'] ?? ''}'),
          const SizedBox(height: 10),
          TextField(
            controller: note,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(approve ? 'قبول' : 'رفض')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy.add(id));
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('adminDecideWalletTopUp')
          .call<Map<String, dynamic>>({
        'id': id,
        'decision': approve ? 'approve' : 'reject',
        if (note.text.trim().isNotEmpty) 'note': note.text.trim(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(approve ? 'تم قبول الطلب' : 'تم رفض الطلب')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_fnError(e))));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  String _when(dynamic ms) {
    if (ms is! num || ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _openReceipt(String url) async {
    if (url.isEmpty) return;
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر فتح الإيصال.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          for (final e in _filters.entries)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                label: Text(e.value),
                selected: _status == e.key,
                onSelected: (_) {
                  setState(() => _status = e.key);
                  _load();
                },
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Row(children: [
          Text('العدد: $_count', style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
          const Spacer(),
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ]),
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                    ]),
                  )
                : _items.isEmpty
                    ? const Center(child: Text('مفيش طلبات في القسم ده.'))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                          itemCount: _items.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final it = _items[i];
                            final id = (it['id'] ?? '').toString();
                            final status = (it['status'] ?? '').toString();
                            final receipt = (it['receiptUrl'] ?? '').toString();
                            final busy = _busy.contains(id);
                            final pending = status == 'pending' || status.isEmpty;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                              title: Text('${it['userName'] ?? it['uid'] ?? 'بدون اسم'} • ${it['amount'] ?? ''}'),
                              subtitle: Text([
                                status,
                                _when(it['createdAtMs']),
                                if ((it['note'] ?? '').toString().isNotEmpty) 'ملاحظة: ${it['note']}',
                              ].where((e) => e.isNotEmpty).join(' · ')),
                              trailing: busy
                                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                  : Row(mainAxisSize: MainAxisSize.min, children: [
                                      if (receipt.isNotEmpty)
                                        IconButton(
                                          tooltip: 'الإيصال',
                                          onPressed: () => _openReceipt(receipt),
                                          icon: const Icon(Icons.receipt_long_outlined),
                                        ),
                                      if (pending) ...[
                                        IconButton(
                                          tooltip: 'قبول',
                                          onPressed: () => _decide(it, true),
                                          icon: const Icon(Icons.check_circle_outline, color: Colors.green),
                                        ),
                                        IconButton(
                                          tooltip: 'رفض',
                                          onPressed: () => _decide(it, false),
                                          icon: const Icon(Icons.cancel_outlined, color: Colors.red),
                                        ),
                                      ],
                                    ]),
                            );
                          },
                        ),
                      ),
      ),
    ]);
  }
}
