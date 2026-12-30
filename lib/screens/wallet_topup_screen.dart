import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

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
    final before = await PaymentCheckoutService.instance.walletBalance();
    WalletTopup topup;
    try {
      topup = await PaymentCheckoutService.instance.createWalletTopup(v);
    } on PaymentUnavailableException catch (e) {
      if (mounted) setState(() { _busy = false; _msg = e.message; });
      return;
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          final m = (e.message ?? '').trim();
          _msg = m.isEmpty ? 'تعذر بدء الشحن (${e.code})' : m;
        });
      }
      return;
    } catch (_) {
      if (mounted) setState(() { _busy = false; _msg = 'تعذر بدء الشحن'; });
      return;
    }
    if (!topup.ready) {
      if (mounted) setState(() { _busy = false; _msg = PaymentCheckoutService.unavailableText; });
      return;
    }
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(topup.checkoutUrl), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!mounted) return;
    if (!opened) {
      setState(() { _busy = false; _msg = 'تعذر فتح صفحة الدفع — جرّب تاني'; });
      return;
    }
    setState(() => _busy = false);
    final paid = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _WalletTopUpWaitScreen(amount: v, balanceBefore: before),
    ));
    if (!mounted) return;
    if (paid == true) Navigator.pop(context, true);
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

/// بعد الرجوع من صفحة الدفع: بنسأل `getMyWallet` لحد ما الرصيد يزيد (بحد أقصى ~٢ دقيقة).
/// الرصيد بيتضاف على السيرفر لما باي موب يأكد، مش من رد الواجهة.
class _WalletTopUpWaitScreen extends StatefulWidget {
  const _WalletTopUpWaitScreen({required this.amount, this.balanceBefore});
  final num amount;
  final num? balanceBefore;

  @override
  State<_WalletTopUpWaitScreen> createState() => _WalletTopUpWaitScreenState();
}

class _WalletTopUpWaitScreenState extends State<_WalletTopUpWaitScreen> {
  Timer? _timer;
  int _tries = 0;
  num? _balance;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_tries >= 30 || _done) {
      _timer?.cancel();
      return;
    }
    _tries++;
    final b = await PaymentCheckoutService.instance.walletBalance();
    if (!mounted) return;
    setState(() {
      if (b != null) _balance = b;
      final before = widget.balanceBefore;
      if (b != null && before != null && b > before + 0.001) _done = true;
    });
    if (_done) _timer?.cancel();
  }

  static String _money(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('حالة الشحن')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(26),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(_done ? Icons.check_circle : Icons.hourglass_bottom, size: 72, color: _done ? const Color(0xFF15803D) : AppColors.accent),
            const SizedBox(height: 16),
            Text(_done ? 'تم شحن المحفظة' : 'جاري تأكيد الشحن...',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            if (_balance != null)
              Text('الرصيد الحالي: ${_money(_balance!)} جنيه', style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 8),
            const Text('الرصيد بيزيد بعد تأكيد بوابة الدفع. لو الدفع تم ومظهرش، اضغط تحديث.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.6)),
            const SizedBox(height: 18),
            if (_done)
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تمام'))
            else
              OutlinedButton(onPressed: _poll, child: const Text('تحققت')),
          ]),
        ),
      ),
    );
  }
}
