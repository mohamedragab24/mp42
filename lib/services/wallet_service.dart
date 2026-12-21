import 'package:cloud_firestore/cloud_firestore.dart';

/// حركة في محفظة المستخدم — نفس مستند users/{uid}/transactions اللي بتقراه المنصة.
class WalletTx {
  final String id;
  final String type;
  final double amount;
  final double fee;
  final String status;
  final DateTime? at;
  final String label;
  final String reference;

  const WalletTx({
    required this.id,
    required this.type,
    required this.amount,
    required this.fee,
    required this.status,
    required this.at,
    required this.label,
    required this.reference,
  });

  bool get isCredit => type == 'deposit' || type == 'earning' || type == 'refund';
  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected' || status == 'cancelled';

  String get statusLabel {
    if (status == 'completed') return 'ناجحة';
    if (isRejected) return 'مرفوضة';
    return 'قيد الانتظار';
  }

  static const _typeLabels = <String, String>{
    'deposit': 'إيداع رصيد',
    'withdrawal': 'سحب أرباح',
    'earning': 'أرباح',
    'refund': 'استرداد',
    'payment': 'دفع',
    'group_subscription': 'اشتراك مجموعة',
    'group_bill': 'فاتورة مجموعة',
    'course': 'شراء كورس',
    'istifham': 'دفع استفهام',
    'transfer': 'تحويل',
  };

  static double _num(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0;
  }

  static DateTime? _date(dynamic v) {
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    return null;
  }

  factory WalletTx.fromMap(String id, Map<String, dynamic> m) {
    final direct = (m['details'] ?? m['description'] ?? m['reason'] ?? m['label'] ?? '').toString().trim();
    final type = (m['type'] ?? '').toString();
    final ref = (m['courseName'] ?? m['groupName'] ?? m['requestTitle'] ?? m['studentName'] ?? '').toString();
    var label = direct;
    if (label.isEmpty) {
      final byType = _typeLabels[type];
      label = byType == null ? 'معاملة على المحفظة' : (ref.isEmpty ? byType : '$byType: $ref');
    }
    final purpose = m['purpose'];
    if (label.isEmpty && purpose is Map && purpose['label'] != null) label = purpose['label'].toString();
    final reference = (m['orderNumber'] ?? m['transactionNumber'] ?? m['reference'] ?? m['invoiceNumber'] ?? m['paymentId'] ?? m['courseId'] ?? '').toString();
    return WalletTx(
      id: id,
      type: type,
      amount: _num(m['amount']),
      fee: _num(m['fee']),
      status: (m['status'] ?? '').toString(),
      at: _date(m['timestamp'] ?? m['createdAt'] ?? m['at']),
      label: label,
      reference: reference,
    );
  }
}

/// رصيد المحفظة وسجل الحركات.
///
/// نفس ترتيب المصدر اللي بتستخدمه المنصة (صفحة المحفظة وحوار الشراء):
/// wallets/{uid}.balance ← users/{uid}.balance ← مجموع السجل (users/{uid}/transactions).
/// السبب: مستند wallets ممكن يكون مرفوض بالقراءة أو غير موجود، وساعتها الرصيد
/// ما ينفعش يظهر صفر لأن الصفر بيمنع الشراء من الرصيد.
class WalletService {
  final FirebaseFirestore _db;

  WalletService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  Future<List<WalletTx>> transactions(String uid) async {
    try {
      final snap = await _db
          .collection('users')
          .doc(uid)
          .collection('transactions')
          .orderBy('timestamp', descending: true)
          .limit(100)
          .get()
          .timeout(const Duration(seconds: 10));
      return snap.docs.map((d) => WalletTx.fromMap(d.id, d.data())).toList();
    } catch (_) {
      return const [];
    }
  }

  /// مجموع السجل: الإيداع/الأرباح/الاسترداد بالزيادة، والباقي بالنقص،
  /// والحركات المرفوضة/المعلّقة/الملغاة مش محسوبة.
  static double ledgerBalance(List<WalletTx> txs) {
    var total = 0.0;
    for (final tx in txs) {
      if (tx.status == 'rejected' || tx.status == 'pending' || tx.status == 'cancelled') continue;
      total += tx.isCredit ? tx.amount : -tx.amount;
    }
    return total;
  }

  Future<double> _walletDoc(String uid) async {
    try {
      final snap = await _db.collection('wallets').doc(uid).get().timeout(const Duration(seconds: 8));
      final b = snap.data()?['balance'];
      if (b is num) return b.toDouble();
      if (b != null) return double.tryParse(b.toString()) ?? double.nan;
    } catch (_) {}
    return double.nan;
  }

  Future<double> _legacyBalance(String uid) async {
    try {
      final snap = await _db.collection('users').doc(uid).get().timeout(const Duration(seconds: 8));
      final b = snap.data()?['balance'];
      if (b is num) return b.toDouble();
      if (b != null) return double.tryParse(b.toString()) ?? double.nan;
    } catch (_) {}
    return double.nan;
  }

  /// الرصيد المتاح: wallets ← users.balance ← السجل.
  Future<double> balance(String uid, {List<WalletTx>? txs}) async {
    final w = await _walletDoc(uid);
    if (!w.isNaN) return w;
    final legacy = await _legacyBalance(uid);
    if (!legacy.isNaN) return legacy;
    return ledgerBalance(txs ?? await transactions(uid));
  }

  /// الرصيد + السجل مرة واحدة، للشاشات اللي بتعرض الاتنين.
  Future<({double balance, List<WalletTx> txs})> load(String uid) async {
    final txs = await transactions(uid);
    final b = await balance(uid, txs: txs);
    return (balance: b, txs: txs);
  }
}
