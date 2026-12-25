import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/api_functions.dart';
import '../services/payment_receipt_service.dart';
import '../theme/app_theme.dart';

/// A-15: شحن المحفظة من جوه التطبيق على أندرويد — نفس سلوك
/// `desktop_wallet_topup_screen.dart` بالظبط، بس بواجهة الموبايل.
///
/// السيرفر: `requestWalletTopUp {amount, phone, receiptKey}` (حد أدنى ١٠ وأقصى ٥٠٠٠٠،
/// وبحد أقصى ٥ طلبات معلقة بكود TOO_MANY_PENDING). الإيصال بيترفع الأول على
/// `createWalletTopUpReceiptUrl {contentType, size}` ثم PUT على الرابط الموقّع،
/// وبتبعته بالـ`key` (السيرفر بيتأكد إنه تحت `wallet-receipts/<uid>/`).
class WalletTopUpScreen extends StatefulWidget {
  const WalletTopUpScreen({super.key, this.initialAmount});

  final int? initialAmount;

  @override
  State<WalletTopUpScreen> createState() => _WalletTopUpScreenState();
}

class _WalletTopUpScreenState extends State<WalletTopUpScreen> {
  final _phone = TextEditingController();
  final _customCtrl = TextEditingController();

  static const _presets = <int>[50, 100, 250, 500];
  static const _minAmount = 10;
  static const _maxAmount = 50000;

  int _amount = 100;
  bool _custom = false;
  PickedReceipt? _receipt;
  bool _busy = false;
  String? _msg;
  String _state = 'idle'; // idle | sent | approved
  Timer? _poll;
  double? _balanceBefore;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialAmount;
    if (initial != null && initial > 0) {
      _amount = initial;
      if (!_presets.contains(initial)) {
        _custom = true;
        _customCtrl.text = '$initial';
      }
    }
    _loadBalance();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _phone.dispose();
    _customCtrl.dispose();
    super.dispose();
  }

  FirebaseFunctions get _fn => FirebaseFunctions.instanceFor(region: 'us-central1');

  int get _amountValue {
    if (!_custom) return _amount;
    return int.tryParse(_customCtrl.text.trim()) ?? 0;
  }

  double _balanceOf(Map<String, dynamic> r) {
    final v = r['balance'] ?? r['walletBalance'] ?? (r['wallet'] is Map ? (r['wallet'] as Map)['balance'] : null);
    return v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
  }

  Future<void> _loadBalance() async {
    try {
      final res = await _fn.httpsCallable('getMyWallet').call<Map<String, dynamic>>({});
      _balanceBefore ??= _balanceOf(res.data);
    } catch (_) {
      // الرصيد تحسين اختياري — الطلب نفسه مش متوقف عليه.
    }
  }

  /// بعد الإرسال بنعيد قراءة المحفظة كل ٣٠ ثانية لحد ما الرصيد يزيد.
  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) async {
      try {
        final res = await _fn.httpsCallable('getMyWallet').call<Map<String, dynamic>>({});
        final now = _balanceOf(res.data);
        if (_balanceBefore != null && now > _balanceBefore! + 0.001) {
          _poll?.cancel();
          if (!mounted) return;
          setState(() {
            _state = 'approved';
            _msg = 'تم تأكيد الشحن، الرصيد بقى ${now.toStringAsFixed(2)} ج.م.';
          });
        }
      } catch (_) {}
    });
  }

  String _friendly(Object e) {
    final text = e is FirebaseFunctionsException ? '${e.code} ${e.message ?? ''} ${e.details ?? ''}' : '$e';
    if (text.contains('STORAGE_NOT_CONFIGURED')) {
      return 'رفع الإيصالات مش متظبط على السيرفر دلوقتي. ابعت الإيصال للدعم أو حاول تاني بعد شوية.';
    }
    if (text.contains('permission-denied')) {
      return 'الإيصال مرفوع على حساب تاني. اختاره وارفعه تاني.';
    }
    if (text.contains('TOO_MANY_PENDING')) {
      return 'عندك ٥ طلبات شحن معلقة بالفعل. استنى لحد ما يتم مراجعتهم قبل ما تبعت طلب جديد.';
    }
    if (text.toLowerCase().contains('minimum') || text.contains('الحد الأدنى')) {
      return 'أقل مبلغ للشحن $_minAmount ج.م.';
    }
    if (text.toLowerCase().contains('maximum') || text.contains('الحد الأقصى')) {
      return 'أقصى مبلغ للشحن $_maxAmount ج.م.';
    }
    if (e is FirebaseFunctionsException && (e.message ?? '').trim().isNotEmpty) return e.message!.trim();
    return 'تعذّر إرسال طلب الشحن، حاول تاني.';
  }

  /// يرفع صورة الإيصال على الرابط الموقّع ويرجّع `key` بتاعها في R2.
  /// العقد: `createWalletTopUpReceiptUrl {contentType, size}` →
  /// `{url, key, method:'PUT', expiresSeconds, headers:{'Content-Type': ...}}`.
  Future<String> _uploadReceipt(PickedReceipt r) async {
    final up = await _fn.httpsCallable('createWalletTopUpReceiptUrl').call<Map<String, dynamic>>({
      'contentType': r.contentType,
      'size': r.bytes.length,
    });
    final url = (up.data['url'] ?? '').toString();
    final key = (up.data['key'] ?? '').toString();
    if (url.isEmpty || key.isEmpty) throw Exception('تعذّر تجهيز رفع الإيصال');
    final rawHeaders = up.data['headers'];
    final headers = <String, String>{
      'Content-Type': r.contentType,
      if (rawHeaders is Map)
        for (final e in rawHeaders.entries) '${e.key}': '${e.value}',
    };
    final put = await http.put(Uri.parse(url), headers: headers, body: r.bytes).timeout(const Duration(minutes: 2));
    if (put.statusCode < 200 || put.statusCode >= 300) {
      throw Exception('تعذّر رفع صورة الإيصال');
    }
    return key;
  }

  Future<void> _send() async {
    final amount = _amountValue;
    if (amount < _minAmount || amount > _maxAmount) {
      setState(() => _msg = 'المبلغ لازم يكون بين $_minAmount و$_maxAmount ج.م.');
      return;
    }
    if (_phone.text.trim().length < 8) {
      setState(() => _msg = 'اكتب رقم الحساب/الهاتف اللي حوّلت منه');
      return;
    }
    final receipt = _receipt;
    if (receipt == null) {
      setState(() => _msg = 'لازم ترفع صورة إيصال التحويل');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      // الإيصال مطلوب: السيرفر بياخد receiptKey (أو receiptUrl القديم).
      final receiptKey = await _uploadReceipt(receipt);
      final res = await _fn.httpsCallable('requestWalletTopUp').call<Map<String, dynamic>>({
        'amount': amount,
        'phone': _phone.text.trim(),
        'receiptKey': receiptKey,
      });
      final status = (res.data['status'] ?? 'pending').toString();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _state = status == 'approved' ? 'approved' : 'sent';
        _msg = status == 'approved'
            ? 'تم الشحن فورًا.'
            : 'تم إرسال طلب الشحن وهو قيد المراجعة. الرصيد هيتحدّث لوحده أول ما يتوافق عليه.';
      });
      if (_state == 'sent') _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = _friendly(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _state == 'sent' || _state == 'approved';
    return Scaffold(
      appBar: AppBar(title: const Text('شحن الرصيد'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          const Text('اختار المبلغ', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in _presets)
              ChoiceChip(
                label: Text('$a ج.م'),
                selected: !_custom && _amount == a,
                onSelected: (_) {
                  if (done) return;
                  setState(() {
                    _custom = false;
                    _amount = a;
                  });
                },
              ),
            ChoiceChip(
              label: const Text('مبلغ تاني'),
              selected: _custom,
              onSelected: (_) {
                if (done) return;
                setState(() => _custom = true);
              },
            ),
          ]),
          if (_custom) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _customCtrl,
              keyboardType: TextInputType.number,
              enabled: !done,
              decoration: const InputDecoration(
                labelText: 'المبلغ بالجنيه',
                helperText: 'من ١٠ لـ٥٠٠٠٠ ج.م',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: 20),
          const Text('طريقة الدفع', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 8),
          const Text(
            'حوّل المبلغ على رقم الحساب اللي هيوصلك من الدعم، وبعدها اكتب رقمك وارفع صورة الإيصال.',
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            enabled: !done,
            decoration: const InputDecoration(labelText: 'رقم الحساب/الهاتف اللي حوّلت منه'),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text(_receipt == null ? 'مفيش إيصال مرفوع' : _receipt!.name)),
            TextButton(
              onPressed: done
                  ? null
                  : () async {
                      try {
                        final r = await PaymentReceiptService.instance.pick();
                        if (r != null && mounted) setState(() => _receipt = r);
                      } catch (e) {
                        if (mounted) setState(() => _msg = PaymentReceiptService.notImageText);
                      }
                    },
              child: const Text('اختار صورة الإيصال'),
            ),
          ]),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: FilledButton(
              key: const ValueKey('wallet-topup-send'),
              onPressed: _busy || done ? null : _send,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(done ? 'الطلب اتسجل' : 'أرسل طلب الشحن'),
            ),
          ),
          if (_msg != null) ...[
            const SizedBox(height: 14),
            Text(
              _msg!,
              style: TextStyle(
                color: _state == 'idle' ? Colors.red : AppColors.primaryDark,
                fontWeight: FontWeight.w700,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
