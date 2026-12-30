import '../../services/desktop_payments_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_receipt_service.dart';
import '../../services/payment_receipt_service.dart';
import '../../theme/app_theme.dart';

/// شحن المحفظة من جوه التطبيق على ويندوز (W-17).
///
/// الطالب بيختار مبلغ، يحوّل على رقم الحساب، ويرفع صورة الإيصال. الطلب بيتكتب
/// في walletTopUps بحالة pending والأدمن بيوافق عليه من لوحة الإدارة.
class DesktopWalletTopUpScreen extends StatefulWidget {
  const DesktopWalletTopUpScreen({super.key, this.initialAmount});

  final int? initialAmount;

  @override
  State<DesktopWalletTopUpScreen> createState() => _DesktopWalletTopUpScreenState();
}

class _DesktopWalletTopUpScreenState extends State<DesktopWalletTopUpScreen> {
  final _actions = DesktopActionsService.instance;
  final _phone = TextEditingController();

  static const _presets = <int>[50, 100, 250, 500];

  int _amount = 100;
  bool _custom = false;
  final _customCtrl = TextEditingController();
  PickedReceipt? _receipt;
  bool _busy = false;
  String? _msg;
  String _state = 'idle'; // idle | sent | approved
  Timer? _poll;
  double? _balanceBefore;

  @override
  void initState() {
    super.initState();
    if (widget.initialAmount != null && widget.initialAmount! > 0) {
      _amount = widget.initialAmount!;
      if (!_presets.contains(_amount)) {
        _custom = true;
        _customCtrl.text = '$_amount';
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

  double _balanceOf(Map<String, dynamic> r) {
    final v = r['balance'] ?? r['walletBalance'] ?? (r['wallet'] is Map ? (r['wallet'] as Map)['balance'] : null);
    return v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
  }

  Future<void> _loadBalance() async {
    try {
      final r = await _actions.call('getMyWallet', const {});
      _balanceBefore ??= _balanceOf(r);
    } catch (_) {}
  }

  int get _amountValue {
    if (!_custom) return _amount;
    return int.tryParse(_customCtrl.text.trim()) ?? 0;
  }

  /// بعد الإرسال بنعيد تحميل المحفظة كل ٣٠ ثانية لحد ما الرصيد يتغير.
  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) async {
      try {
        final r = await _actions.call('getMyWallet', const {});
        final now = _balanceOf(r);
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

  Future<void> _send() async {
    final amount = _amountValue;
    if (amount <= 0) {
      setState(() => _msg = 'اختار مبلغ صحيح');
      return;
    }
    if (_phone.text.trim().length < 8) {
      setState(() => _msg = 'اكتب رقم الحساب/الهاتف اللي حوّلت منه');
      return;
    }
    if (_receipt == null) {
      setState(() => _msg = 'لازم ترفع صورة إيصال التحويل');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      // رفع الإيصال الأول (رابط رفع من السيرفر) ثم إنشاء طلب الشحن.
      String receiptUrl = '';
      try {
        final up = await _actions.call('createWalletTopUpReceiptUrl', {
          'fileName': _receipt!.name,
          'contentType': _receipt!.contentType,
          'size': _receipt!.bytes.length,
        });
        final putUrl = (up['url'] ?? '').toString();
        final key = (up['key'] ?? '').toString();
        if (putUrl.isNotEmpty) {
          await DesktopReceiptService.instance.uploadRaw(putUrl, _receipt!.contentType, _receipt!.bytes);
          receiptUrl = (up['publicUrl'] ?? key).toString();
        }
      } catch (_) {
        // مفيش رابط رفع: بنبعت الطلب من غير مرفق، والأدمن يطلبه من المستخدم.
      }
      // شحن الرصيد بقى عبر بوابة الدفع (باي موب): نية دفع kind=wallet_topup
      // والسيرفر بيزوّد الرصيد بعد التأكيد.
      if (!mounted) return;
      final url = await DesktopPaymentsService.instance.createTopup(amount);
      setState(() => _busy = false);
      if (url.isEmpty) {
        setState(() => _msg = 'الدفع غير متاح حاليًا.');
        return;
      }
      try {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      } catch (_) {
        if (mounted) setState(() => _msg = 'تعذّر فتح صفحة الدفع.');
        return;
      }
      // بعد الدفع: نعيد قراءة الرصيد من السيرفر.
      if (mounted) _loadBalance();
      if (_state == 'sent') _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('شحن الرصيد'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('اختار المبلغ', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final a in _presets)
              ChoiceChip(
                label: Text('$a ج.م'),
                selected: !_custom && _amount == a,
                onSelected: (_) => setState(() {
                  _custom = false;
                  _amount = a;
                }),
              ),
            ChoiceChip(
              label: const Text('مبلغ تاني'),
              selected: _custom,
              onSelected: (_) => setState(() => _custom = true),
            ),
          ]),
          if (_custom) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _customCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'المبلغ بالجنيه'),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: 20),
          const Text('طريقة الدفع', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 8),
          const Text('حوّل المبلغ على رقم الحساب اللي هيوصلك من الدعم، وبعدها اكتب رقمك وارفع صورة الإيصال.',
              style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'رقم الحساب/الهاتف اللي حوّلت منه'),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text(_receipt == null ? 'مفيش إيصال مرفوع' : _receipt!.name)),
            TextButton(
              onPressed: () async {
                try {
                  final r = await DesktopReceiptService.instance.pick();
                  if (r != null && mounted) setState(() => _receipt = r);
                } catch (e) {
                  if (mounted) setState(() => _msg = '$e');
                }
              },
              child: const Text('اختار صورة الإيصال'),
            ),
          ]),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _busy || _state == 'sent' ? null : _send,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(_state == 'sent' ? 'الطلب قيد المراجعة' : 'أرسل طلب الشحن'),
            ),
          ),
          if (_msg != null) ...[
            const SizedBox(height: 14),
            Text(_msg!, style: TextStyle(color: _state == 'sent' ? AppColors.primaryDark : Colors.red, fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }
}
