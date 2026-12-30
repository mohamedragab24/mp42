import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'api_functions.dart';

/// سطر في دفتر الحساب (مدفوعات أو مستحقات).
/// الأرقام كلها من السيرفر: مفيش أي حساب مبالغ أو حالات في التطبيق.
class LedgerRow {
  final String id;
  final String kind; // جلسة / كورس / اشتراك مجموعة / ترقية شريحة / إضافة مساحة / سحب
  final String status; // خالص / معلقة / مستردة / مرفوضة ...
  final num amount;
  final String method; // الوسيلة
  final String providerRef; // رقم العملية من المزوّد
  final String reference; // المرجع
  final String date; // التاريخ
  final String paidDate; // تاريخ الصرف (للسحب)
  final String account; // الحساب البنكي اللي اتحول عليه
  final String note; // سبب الرفض أو ملاحظة

  const LedgerRow({
    required this.id,
    required this.kind,
    required this.status,
    required this.amount,
    required this.method,
    required this.providerRef,
    required this.reference,
    required this.date,
    required this.paidDate,
    required this.account,
    required this.note,
  });

  static String _s(Object? v) => v == null ? '' : v.toString();

  static String _date(Object? v) {
    if (v == null) return '';
    if (v is Timestamp) {
      final d = v.toDate();
      return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
    }
    if (v is num) {
      final d = DateTime.fromMillisecondsSinceEpoch(v.toInt());
      return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
    }
    return v.toString();
  }

  /// حالات السيرفر: pending (محجوز) / available (متاح) / paid / rejected / refunded.
  static String statusAr(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'pending':
        return 'محجوز';
      case 'available':
        return 'متاح';
      case 'paid':
        return 'مدفوع';
      case 'rejected':
        return 'مرفوض';
      case 'refunded':
        return 'مسترد';
      default:
        return raw;
    }
  }

  factory LedgerRow.fromMap(Map<dynamic, dynamic> m) {
    final amount = m['amount'] ?? m['amountEgp'] ?? m['total'] ?? m['value'] ?? 0;
    return LedgerRow(
      id: _s(m['id'] ?? m['docId'] ?? m['operationId']),
      kind: _s(m['source'] ?? m['type'] ?? m['kind'] ?? m['itemType'] ?? m['purpose']),
      status: statusAr(_s(m['status'] ?? m['state'])),
      amount: amount is num ? amount : num.tryParse(_s(amount)) ?? 0,
      method: _s(m['method'] ?? m['paymentMethod'] ?? m['provider']),
      providerRef: _s(m['providerRef'] ?? m['transactionId'] ?? m['providerTxnId'] ?? m['operationNumber'] ?? m['chargeId']),
      reference: _s(m['refId'] ?? m['reference'] ?? m['ref'] ?? m['invoiceId']),
      date: _date(m['createdAt'] ?? m['date'] ?? m['settleAt'] ?? m['paidAt'] ?? m['at']),
      paidDate: _date(m['paidAt'] ?? m['payoutAt'] ?? m['transferredAt']),
      account: _s(m['account'] ?? m['iban'] ?? m['bankAccount'] ?? m['accountLast4']),
      note: _s(m['rejectionReason'] ?? m['reason'] ?? m['note']),
    );
  }
}

/// AND-16 / AND-19: دفتر الحساب — «مدفوعاتي» من payments_ledger و«مستحقاتي» من earnings_ledger.
/// بيقرا من getMyLedger، ولو الدالة مش متاحة بيقرا المجموعتين مباشرة (قواعد الأمان بتسمح لصاحب الحساب بس).
class LedgerService {
  LedgerService._();
  static final LedgerService instance = LedgerService._();

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  /// getMyLedgers: {payments:{settled,pending,refunded}, earnings:{settled,pending}, withdrawals}
  Future<Map<String, dynamic>> _ledgers() async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('getMyLedgers')
          .call<Map<String, dynamic>>({});
      return Map<String, dynamic>.from(res.data);
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  List<LedgerRow> _section(Object? raw, String statusAr) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => LedgerRow.fromMap({...m, if (!m.containsKey('status')) 'status': statusAr}))
        .where((r) => r.id.isNotEmpty || r.amount != 0)
        .toList();
  }

  Future<Map<String, dynamic>> _all() async {
    // getMyLedger، ولو مش موجودة getMyPaymentLedger بنفس البيانات (عقد وكيل الدفع).
    for (final fn in const ['getMyLedger', 'getMyPaymentLedger']) {
      try {
        final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
            .httpsCallable(fn)
            .call<Map<String, dynamic>>({});
        final data = Map<String, dynamic>.from(res.data);
        if (data.isNotEmpty) return data;
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  List<LedgerRow> _rows(Object? raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => LedgerRow.fromMap(m))
        .where((r) => r.id.isNotEmpty || r.amount != 0)
        .toList();
  }

  Future<List<LedgerRow>> _fromCollection(String name) async {
    final uid = _uid;
    if (uid == null) return const [];
    try {
      final snap = await FirebaseFirestore.instance
          .collection(name)
          .where('uid', isEqualTo: uid)
          .limit(100)
          .get();
      return snap.docs.map((d) => LedgerRow.fromMap({...d.data(), 'id': d.id})).toList();
    } catch (_) {
      return const [];
    }
  }

  /// رصيد المحفظة من `getMyLedgers.wallet.balance` (احتياطي لو getMyWallet مش متاحة).
  Future<num?> walletBalance() async {
    try {
      final l = await _ledgers();
      final w = l['wallet'];
      if (w is Map) {
        final b = w['balance'];
        if (b is num) return b;
        return num.tryParse('${b ?? ''}');
      }
      final b = l['balance'];
      return b is num ? b : num.tryParse('${b ?? ''}');
    } catch (_) {
      return null;
    }
  }

  Future<List<LedgerRow>> payments() async {
    final l = await _ledgers();
    final p = l['payments'];
    if (p is Map) {
      final rows = <LedgerRow>[
        ..._section(p['settled'], 'paid'),
        ..._section(p['pending'], 'pending'),
        ..._section(p['refunded'], 'refunded'),
      ];
      if (rows.isNotEmpty) return rows;
    }
    final d = await _all();
    final rows = _rows(d['payments'] ?? d['paymentsLedger']);
    if (rows.isNotEmpty) return rows;
    return await _fromCollection('payments_ledger');
  }

  Future<List<LedgerRow>> earnings() async {
    final l = await _ledgers();
    final e = l['earnings'];
    if (e is Map) {
      final rows = <LedgerRow>[
        ..._section(e['settled'], 'available'),
        ..._section(e['pending'], 'pending'),
      ];
      if (rows.isNotEmpty) return rows;
    }
    final d = await _all();
    final rows = _rows(d['earnings'] ?? d['earningsLedger']);
    if (rows.isNotEmpty) return rows;
    return await _fromCollection('earnings_ledger');
  }

  /// طلب صرف من المستحقات (مش من أي رصيد محفظة).
  Future<Map<String, dynamic>> requestPayout({
    required num amount,
    required String bankName,
    required String accountNumber,
  }) async {
    final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('requestPayout')
        .call<Map<String, dynamic>>({
      'amount': amount,
      'bankName': bankName,
      'accountNumber': accountNumber,
    });
    return Map<String, dynamic>.from(res.data);
  }

  /// AND-07: مجاميع «محجوز/متاح» من getMyEarnings (الأدق من جمع السطور).
  Future<Map<String, dynamic>> earningsTotals() async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('getMyEarnings')
          .call<Map<String, dynamic>>({});
      return Map<String, dynamic>.from(res.data);
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<List<LedgerRow>> withdrawals() async {
    final l = await _ledgers();
    final w = _section(l['withdrawals'], '');
    if (w.isNotEmpty) return w;
    final d = await _all();
    final rows = _rows(d['withdrawals'] ?? d['payouts']);
    if (rows.isNotEmpty) return rows;
    final e = await earnings();
    return e.where((r) {
      final t = '${r.kind} ${r.status}'.toLowerCase();
      return t.contains('withdraw') || t.contains('payout') || t.contains('سحب') || t.contains('صرف');
    }).toList();
  }
}
