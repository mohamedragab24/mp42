import 'package:flutter/material.dart';

import '../services/payment_checkout_service.dart';
import '../theme/app_theme.dart';

/// شحن المحفظة عبر بوابة الدفع (باي موب): مبلغ → createPaymentIntent {kind:'wallet_topup'} →
/// checkout → شاشة حالة من getPaymentStatus. مفيش تحويل يدوي ولا إيصال ولا محافظ قديمة.
class WalletTopUpScreen extends StatefulWidget {
  const WalletTopUpScreen({super.key, this.initialAmount});

  final num? initialAmount;

  @override
  State<WalletTopUpScreen> createState() => _WalletTopUpScreenState();
}

class _WalletTopUpScreenState extends State<WalletTopUpScreen> {
  late final TextEditingController _amount =
      TextEditingController(text: widget.initialAmount == null ? '' : '${widget.initialAmount!.toInt()}');
  bool _busy = false;
  String? _msg;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _topUp() async {
    final v = num.tryParse(_amount.text.trim().replaceAll(',', ''));
    if (v == null || v <= 0) {
      setState(() => _msg = 'اكتب مبلغ صحيح');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    final paid = await PaymentCheckoutService.instance.run(
      context,
      kind: 'wallet_topup',
      id: '',
      meta: {'amount': v},
      title: 'شحن المحفظة',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (paid) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم شحن المحفظة.')));
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('شحن الرصيد')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('المبلغ بالجنيه', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(hintText: 'مثال: 100'),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            for (final v in const [50, 100, 200, 500])
              ActionChip(
                label: Text('$v'),
                onPressed: _busy ? null : () => setState(() => _amount.text = '$v'),
              ),
          ]),
          const SizedBox(height: 16),
          const Text('الشحن بيتم عبر بوابة الدفع (باي موب). الرصيد بيزيد بعد تأكيد السيرفر للعملية.',
              style: TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.6)),
          if (_msg != null) ...[
            const SizedBox(height: 10),
            Text(_msg!, style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _topUp,
            child: _busy
                ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('اشحن'),
          ),
        ],
      ),
    );
  }
}
