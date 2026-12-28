import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../services/desktop_receipt_service.dart';
import '../../services/payment_receipt_service.dart';
import '../../theme/app_theme.dart';

/// قبول عرض استفهام ودفعه من ويندوز (W-15).
///
/// الطالب بيشوف ملخص العرض، يختار رصيد المحفظة أو دفع خارجي بإيصال، وبعدها
/// بندور على حالة الدفع من السيرفر كل ١٠ ثواني لحد paid/pending_verification.
class DesktopIstifhamPayScreen extends StatefulWidget {
  const DesktopIstifhamPayScreen({
    super.key,
    required this.offerId,
    required this.requestId,
    required this.amount,
    this.currency = 'EGP',
    this.groupId = '',
    this.offerType = '',
    this.durationLabel = '',
  });

  final String offerId;
  final String requestId;
  final num amount;
  final String currency;
  final String groupId;
  final String offerType;
  final String durationLabel;

  @override
  State<DesktopIstifhamPayScreen> createState() => _DesktopIstifhamPayScreenState();
}

class _DesktopIstifhamPayScreenState extends State<DesktopIstifhamPayScreen> {
  final _actions = DesktopActionsService.instance;
  final _phone = TextEditingController();

  String _method = 'wallet';
  PickedReceipt? _receipt;
  bool _busy = false;
  String? _error;
  String? _info;
  String? _paymentId;
  String _status = '';
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    _phone.dispose();
    super.dispose();
  }

  String get _amountText => '${widget.amount.toStringAsFixed(widget.amount % 1 == 0 ? 0 : 2)} ${widget.currency == 'EGP' ? 'ج.م' : widget.currency}';

  Future<void> _pay() async {
    if (_method == 'external') {
      if (_phone.text.trim().length < 8) {
        setState(() => _error = 'اكتب رقم الحساب/الهاتف اللي دفعت منه');
        return;
      }
      if (_receipt == null) {
        setState(() => _error = 'لازم ترفع صورة إيصال الدفع');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final r = await _actions.call('payIstifham', {
        'offerId': widget.offerId,
        'requestId': widget.requestId,
        'paymentMethod': _method,
        if (_method == 'external') 'phone': _phone.text.trim(),
      });
      var pid = (r['paymentId'] ?? r['id'] ?? r['orderId'] ?? '').toString();
      final needsReceipt = r.containsKey('needsReceipt') ? r['needsReceipt'] == true : _method == 'external';
      var status = (r['status'] ?? '').toString();
      if (needsReceipt && _receipt != null) {
        if (pid.isEmpty) {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _error = 'اتعمل طلب الدفع بس مفيش رقم دفعة لإرفاق الإيصال. جرّب من الموبايل.';
          });
          return;
        }
        final up = await DesktopReceiptService.instance.upload(pid, _receipt!);
        if (!mounted) return;
        if (!up.uploaded) {
          setState(() {
            _busy = false;
            _error = up.error ?? 'تعذر رفع الإيصال';
          });
          return;
        }
        status = up.paymentStatus.isNotEmpty ? up.paymentStatus : 'pending_verification';
        if (up.message.isNotEmpty) _info = up.message;
      }
      _paymentId = pid;
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = status;
      });
      _applyStatus(status);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is DesktopApiException ? e.message : 'تعذّر إتمام الدفع: $e';
      });
    }
  }

  void _applyStatus(String status) {
    if (status == 'paid' || status == 'completed') {
      _poll?.cancel();
      setState(() => _info = 'تم الدفع. تقدر تدخل الاجتماع من الزر اللي تحت.');
      return;
    }
    if (status == 'pending_verification') {
      setState(() => _info = 'الإيصال قيد المراجعة. الحالة هتتحدّث لوحدها.');
    }
    _startPolling();
  }

  void _startPolling() {
    final pid = _paymentId;
    if (pid == null || pid.isEmpty) return;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 10), (_) async {
      try {
        final st = await DesktopReceiptService.instance.checkPaymentStatus(pid);
        if (!mounted) return;
        setState(() => _status = st.status);
        if (st.completed) {
          _poll?.cancel();
          setState(() => _info = 'تم تأكيد الدفع. تقدر تدخل الاجتماع.');
        } else if (st.mismatch) {
          _poll?.cancel();
          setState(() => _error = st.display);
        }
      } catch (_) {}
    });
  }

  bool get _paid => _status == 'paid' || _status == 'completed' || _status == 'pending_verification';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('قبول العرض والدفع'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('ملخص العرض', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 10),
                _row('السعر', _amountText),
                if (widget.offerType.isNotEmpty) _row('النوع', widget.offerType),
                if (widget.durationLabel.isNotEmpty) _row('المدة', widget.durationLabel),
                _row('سطح التشغيل', 'ويندوز'),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          const Text('طريقة الدفع', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          RadioListTile<String>(
            value: 'wallet',
            groupValue: _method,
            onChanged: (v) => setState(() => _method = v ?? 'wallet'),
            title: const Text('رصيد المحفظة'),
          ),
          RadioListTile<String>(
            value: 'external',
            groupValue: _method,
            onChanged: (v) => setState(() => _method = v ?? 'external'),
            title: const Text('دفع خارجي (تحويل + إيصال)'),
          ),
          if (_method == 'external') ...[
            const SizedBox(height: 8),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'رقم الحساب/الهاتف اللي دفعت منه'),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Text(_receipt == null ? 'مفيش إيصال مرفوع' : _receipt!.name)),
              TextButton(
                onPressed: () async {
                  try {
                    final r = await DesktopReceiptService.instance.pick();
                    if (r != null && mounted) setState(() => _receipt = r);
                  } catch (e) {
                    if (mounted) setState(() => _error = '$e');
                  }
                },
                child: const Text('اختار صورة الإيصال'),
              ),
            ]),
          ],
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _busy || _paid ? null : _pay,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(_paid ? 'تم الدفع' : 'اقبل وادفع $_amountText'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
          ],
          if (_info != null) ...[
            const SizedBox(height: 12),
            Text(_info!, style: const TextStyle(color: AppColors.primaryDark, fontWeight: FontWeight.w700)),
          ],
          if (_paid && widget.groupId.isNotEmpty) ...[
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                onPressed: () => context.push('/desktop-group/${widget.groupId}'),
                icon: const Icon(Icons.video_call_outlined),
                label: const Text('دخول الاجتماع'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(
            width: 130,
            child: Text(label, style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w800))),
        ]),
      );
}
