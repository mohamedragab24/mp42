// شاشة الدفع على سطح المكتب (باي موب): جاري التأكيد / نجح / فشل / الدفع غير متاح.
// المصدر الوحيد للحالة هو السيرفر (getPaymentStatus)، مش المتصفح.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/desktop_payments_service.dart';
import '../../theme/app_theme.dart';

class DesktopCheckoutScreen extends StatefulWidget {
  const DesktopCheckoutScreen({
    super.key,
    required this.kind,
    required this.id,
    this.title = '',
    this.amountEgp,
    this.phone = '',
  });

  /// course | istifham | group | storage
  final String kind;
  final String id;
  final String title;
  final num? amountEgp;
  final String phone;

  @override
  State<DesktopCheckoutScreen> createState() => _DesktopCheckoutScreenState();
}

class _DesktopCheckoutScreenState extends State<DesktopCheckoutScreen> {
  PaymentIntent? _intent;
  PaymentStatus _status = PaymentStatus.pending;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final intent = await DesktopPaymentsService.instance.create(
      kind: widget.kind,
      id: widget.id,
      amountEgp: widget.amountEgp,
      phone: widget.phone,
    );
    if (!mounted) return;
    if (intent == null) {
      setState(() {
        _busy = false;
        _status = PaymentStatus.unavailable;
      });
      return;
    }
    final opened = await DesktopPaymentsService.instance.openCheckout(intent);
    if (!mounted) return;
    setState(() {
      _intent = intent;
      _busy = false;
      _error = opened ? null : 'تعذّر فتح صفحة الدفع في المتصفح.';
    });
    unawaited(_poll());
  }

  Future<void> _poll() async {
    final intent = _intent;
    if (intent == null) return;
    final result = await DesktopPaymentsService.instance.waitFor(
      intent.paymentId,
      onTick: (s) {
        if (mounted && s != _status) setState(() => _status = s);
      },
    );
    if (!mounted) return;
    setState(() => _status = result);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title.isEmpty ? 'الدفع' : widget.title),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            key: const ValueKey('desktop-checkout-card'),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: _body(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_busy) {
      return const Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(),
        SizedBox(height: 14),
        Text('جارٍ تجهيز صفحة الدفع...'),
      ]);
    }
    if (_status == PaymentStatus.unavailable) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.payments_outlined, size: 44, color: AppColors.muted),
        const SizedBox(height: 12),
        const Text('الدفع غير متاح حاليًا', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
        const SizedBox(height: 8),
        const Text('بوابة الدفع مش متظبّطة على السيرفر دلوقتي. جرّب تاني بعد شوية أو كلّم الدعم.',
            textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, height: 1.6)),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: () => context.pop(), child: const Text('رجوع')),
      ]);
    }
    switch (_status) {
      case PaymentStatus.paid:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.check_circle_outline, size: 48, color: Color(0xFF15803D)),
          const SizedBox(height: 12),
          const Text('تم الدفع بنجاح', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 8),
          const Text('السيرفر أكّد العملية، والمحتوى اتفتح على حسابك.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('desktop-checkout-done'),
            onPressed: () => context.pop(),
            child: const Text('تمام'),
          ),
        ]);
      case PaymentStatus.failed:
      case PaymentStatus.expired:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.error_outline, size: 48, color: Colors.red.shade600),
          const SizedBox(height: 12),
          Text(_status == PaymentStatus.expired ? 'انتهت مدة صفحة الدفع' : 'الدفع لم يتم',
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 8),
          const Text('العملية ما اتأكدتش من السيرفر. تقدر تجرّب تاني.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('desktop-checkout-retry'),
            onPressed: _start,
            child: const Text('جرّب تاني'),
          ),
        ]);
      case PaymentStatus.pending:
      case PaymentStatus.unavailable:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(height: 14),
          const Text('جاري تأكيد الدفع', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 8),
          const Text('كمّل الدفع في صفحة المتصفح اللي اتفتحت. الشاشة دي بتتأكد من السيرفر لوحدها.',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, height: 1.6)),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12.5)),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 10, children: [
            OutlinedButton(
              key: const ValueKey('desktop-checkout-recheck'),
              onPressed: () async {
                final i = _intent;
                if (i == null) return;
                final s = await DesktopPaymentsService.instance.status(i.paymentId);
                if (!mounted) return;
                setState(() => _status = s);
              },
              child: const Text('تحقق الآن'),
            ),
            OutlinedButton(onPressed: () => context.pop(), child: const Text('رجوع')),
          ]),
        ]);
    }
  }
}
