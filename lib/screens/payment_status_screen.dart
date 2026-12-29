import 'dart:async';

import 'package:flutter/material.dart';

import '../services/payment_checkout_service.dart';
import '../theme/app_theme.dart';

/// شاشة حالة الدفع: بتستعلم من السيرفر (مش من رد الواجهة) لحد ما العملية تبقى نهائية.
/// تنجح → «تم الدفع»، تفشل → «الدفع ما تمّش» مع إعادة المحاولة.
class PaymentStatusScreen extends StatefulWidget {
  final String paymentId;
  final String title;
  const PaymentStatusScreen({super.key, required this.paymentId, this.title = 'حالة الدفع'});

  @override
  State<PaymentStatusScreen> createState() => _PaymentStatusScreenState();
}

class _PaymentStatusScreenState extends State<PaymentStatusScreen> {
  Timer? _timer;
  int _tries = 0;
  PaymentStatus _status = const PaymentStatus(state: PaymentState.pending);

  @override
  void initState() {
    super.initState();
    _poll();
    // كل ٣ ثواني، وبحد أقصى ٤٠ محاولة (~٢ دقيقة) — بعدها «لسه قيد التأكيد».
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_tries >= 40) {
      _timer?.cancel();
      return;
    }
    _tries++;
    final st = await PaymentCheckoutService.instance.status(widget.paymentId);
    if (!mounted) return;
    setState(() => _status = st);
    if (st.finalState) _timer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final s = _status.state;
    final (icon, color, text) = switch (s) {
      PaymentState.paid => (Icons.check_circle, const Color(0xFF15803D), 'تم الدفع بنجاح'),
      PaymentState.failed => (Icons.error_outline, const Color(0xFFB91C1C), 'الدفع ما تمّش'),
      PaymentState.expired => (Icons.timer_off_outlined, const Color(0xFFB45309), 'انتهت مهلة الدفع'),
      PaymentState.refunded => (Icons.undo, const Color(0xFF1D4E89), 'اتم استرداد المبلغ'),
      _ => (Icons.hourglass_bottom, AppColors.accent, 'جاري تأكيد الدفع...'),
    };
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 72, color: color),
            const SizedBox(height: 16),
            Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            if (_status.amountEgp != null)
              Text('المبلغ: ${_status.amountEgp} جنيه', style: const TextStyle(color: AppColors.muted), textAlign: TextAlign.center),
            if (s == PaymentState.pending) ...[
              const SizedBox(height: 16),
              const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5)),
              const SizedBox(height: 10),
              const Text('بنستعلم من السيرفر لحد ما العملية تتأكد.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
            ],
            const SizedBox(height: 22),
            if (s == PaymentState.paid)
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تمام'))
            else if (s == PaymentState.failed || s == PaymentState.expired)
              FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع'))
            else
              OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع')),
          ]),
        ),
      ),
    );
  }
}
