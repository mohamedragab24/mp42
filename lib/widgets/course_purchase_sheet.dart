import 'course_validity.dart';
import 'payment_method_picker.dart';
import '../services/payment_flags.dart';
import '../services/payment_checkout_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/course.dart';
import '../services/api_functions.dart';
import '../services/payment_receipt_service.dart';

/// نافذة شراء كورس (نفس منطق المنصة): الدفع من رصيد المحفظة، أو بطرق الدفع الخارجية
/// (يكتب المستخدم الرقم الذي دفع منه، ويُفعَّل الكورس بعد التحقق من العملية).
/// ترجع true لو تم الشراء/أُرسل الطلب.
Future<bool> showCoursePurchaseSheet(BuildContext context, Course course) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _PurchaseSheet(course: course),
  );
  return r == true;
}

class _PurchaseSheet extends StatefulWidget {
  final Course course;
  const _PurchaseSheet({required this.course});
  @override
  State<_PurchaseSheet> createState() => _PurchaseSheetState();
}

class _PurchaseSheetState extends State<_PurchaseSheet> {
  final _phone = TextEditingController();
  List<Map<String, dynamic>> _methods = [];
  // SHR-41: مفيش محفظة على الموبايل — أول وسيلة دفع مفعّلة هي الافتراضي.
  String _method = kShowWalletPayments ? 'balance' : '';
  double _balance = 0;
  bool _loading = true;
  bool _busy = false;
  String? _msg;
  String? _info;
  PickedReceipt? _receipt;
  String? _paymentId; // دفعة اتعملت وبانتظار إيصال صالح

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = FirebaseFirestore.instance;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    try {
      final ms = await db.collection('paymentMethods').where('active', isEqualTo: true).get();
      _methods = ms.docs.map((d) => {'id': d.id, ...d.data()}).toList();
      if (!kShowWalletPayments && _methods.isNotEmpty && (_method.isEmpty || _method == 'balance')) {
        _method = (_methods.first['id'] ?? '').toString();
      }
    } catch (_) {}
    if (uid != null) {
      try {
        final w = await db.collection('wallets').doc(uid).get();
        final b = w.data()?['balance'];
        if (b is num) _balance = b.toDouble();
      } catch (_) {}
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Map<String, String>> _accounts(Map<String, dynamic> m) {
    final list = m['accounts'];
    final out = <Map<String, String>>[];
    if (list is List) {
      for (final a in list) {
        if (a is Map && (a['number'] ?? '').toString().isNotEmpty) out.add({'label': (a['label'] ?? '').toString(), 'number': a['number'].toString()});
      }
    }
    if (out.isEmpty && (m['accountNumber'] ?? '').toString().isNotEmpty) out.add({'label': (m['name'] ?? '').toString(), 'number': m['accountNumber'].toString()});
    return out;
  }

  Future<void> _buy() async {
    // الدفع من الرصيد بيمشي على المسار القديم (payIstifham/purchaseCourse بالرصيد)،
    // وغير كده بوابة باي موب.
    if (_method == 'balance') return _payWithBalance();
    final paid = await PaymentCheckoutService.instance.run(
      context,
      kind: PaymentCheckoutService.kindCourse,
      id: widget.course.id,
      title: 'شراء الكورس',
    );
    if (paid && mounted) Navigator.pop(context, true);
    return;
  }

  /// الدفع من رصيد المحفظة: `payFromWallet {service:'course', refId: courseId}`.
  /// السعر بيتحسب على السيرفر، وأخطاء failed-precondition بترجع رسالة عربية جاهزة.
  Future<void> _payWithBalance() async {
    setState(() {
      _busy = true;
      _msg = null;
      _info = null;
    });
    try {
      final bal = await PaymentCheckoutService.instance.payFromWallet(
        service: 'course',
        refId: widget.course.id,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      if (bal == null) {
        setState(() => _msg = 'الدفع من الرصيد ما تمّش. جرّب تاني.');
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم شراء الكورس من رصيد المحفظة.')),
      );
      Navigator.pop(context, true);
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      final m = (e.message ?? '').trim();
      setState(() {
        _busy = false;
        _msg = m.isEmpty ? 'تعذر الدفع (${e.code})' : m;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _msg = 'تعذر الدفع: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final price = widget.course.price;
    Map<String, dynamic>? sel;
    for (final m in _methods) {
      if (m['id'] == _method) sel = m;
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: _loading
            ? const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('شراء: ${widget.course.title}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(price <= 0 ? 'مجاني' : '${price.toStringAsFixed(price % 1 == 0 ? 0 : 2)} جنيه', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Text('صلاحية الكورس: ${courseValidityLabel(widget.course.raw)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  if (kShowWalletPayments)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: 'balance',
                      groupValue: _method,
                      onChanged: (v) => setState(() { _method = v!; _paymentId = null; _receipt = null; _msg = null; }),
                      title: const Text('رصيد المحفظة'),
                      subtitle: Text('رصيدك: ${_balance.toStringAsFixed(2)} جنيه'),
                    ),
                  if (_methods.isEmpty && !kShowWalletPayments)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('الدفع غير متاح حاليًا — مفيش وسيلة دفع مفعّلة.',
                          style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFB91C1C))),
                    ),
                  if (_methods.isNotEmpty)
                    PaymentMethodPicker(
                      methods: _methods,
                      value: _method,
                      onChanged: (id) => setState(() { _method = id; _paymentId = null; _receipt = null; _msg = null; }),
                    ),
                  if (sel != null) ...[
                    const Text('حوّل المبلغ على:', style: TextStyle(fontWeight: FontWeight.w700)),
                    for (final a in _accounts(sel))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(a['number']!, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: a['label']!.isEmpty ? null : Text(a['label']!),
                        trailing: IconButton(icon: const Icon(Icons.copy, size: 18), onPressed: () => Clipboard.setData(ClipboardData(text: a['number']!))),
                      ),
                    TextField(controller: _phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'الرقم الذي دفعت منه')),
                    ReceiptPickerField(value: _receipt, onChanged: (v) => setState(() => _receipt = v)),
                  ],
                  if (_msg != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_msg!, style: const TextStyle(color: Color(0xFFDC2626)))),
                  if (_info != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_info!, style: const TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.w700))),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy ? null : _buy,
                      child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_paymentId != null ? 'إعادة المحاولة' : 'تأكيد الشراء'),
                    ),
                  ),
                ]),
              ),
      ),
    );
  }
}
