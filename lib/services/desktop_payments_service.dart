import 'dart:async';

import 'package:url_launcher/url_launcher.dart';

import 'desktop_actions_service.dart';

/// حالة عملية الدفع على السيرفر.
enum PaymentStatus { pending, paid, failed, expired, unavailable }

/// نية دفع: معرّف العملية + رابط checkout باي موب.
class PaymentIntent {
  final String paymentId;
  final String checkoutUrl;
  final int expiresAtMs;

  const PaymentIntent({required this.paymentId, required this.checkoutUrl, this.expiresAtMs = 0});

  bool get ok => paymentId.isNotEmpty && checkoutUrl.isNotEmpty;
}

/// الدفع على سطح المكتب (باي موب عبر السيرفر).
///
/// التطبيق **مش** بيبني بوابة ولا بيلمس كارت: بيطلب نية دفع من السيرفر، بيفتح
/// `checkoutUrl` في المتصفح، وبعد الرجوع بيسأل السيرفر عن حالة العملية.
/// كل أسماء الدوال في مكان واحد هنا عشان أي تغيير في العقد يبقى سطر واحد.
class DesktopPaymentsService {
  DesktopPaymentsService._();
  static final DesktopPaymentsService instance = DesktopPaymentsService._();

  final DesktopActionsService _actions = DesktopActionsService.instance;

  /// اسم دالة إنشاء نية الدفع على السيرفر.
  static const String createFn = 'createPaymentIntent';

  /// اسم دالة استعلام حالة العملية.
  static const String statusFn = 'getPaymentStatus';

  /// صفحة رجوع السيرفر بعد الدفع.
  static const String returnBase = 'https://www.fahemt.online/pay/return';

  /// مدة الانتظار القصوى لتأكيد العملية.
  static const Duration pollEvery = Duration(seconds: 3);
  static const Duration pollTimeout = Duration(minutes: 3);

  static int _ms(dynamic v) {
    if (v is num && v > 0) return v < 100000000000 ? (v * 1000).round() : v.round();
    if (v is String) {
      final n = int.tryParse(v);
      if (n != null && n > 0) return n < 100000000000 ? n * 1000 : n;
      final d = DateTime.tryParse(v);
      if (d != null) return d.millisecondsSinceEpoch;
    }
    return 0;
  }

  /// بينشئ نية دفع. بيرجّع null لو المزود مش متظبّط أو النداء فشل.
  ///
  /// [kind] = course | istifham | group_plan | group_tier | group_students |
  /// storage_addon (و`group`/`storage` كاختصار).
  ///
  /// المبلغ بيتحدد على السيرفر — مفيش `amountEgp` في الطلب.
  Future<PaymentIntent?> create({
    required String kind,
    required String id,
    num? amountEgp,
    String phone = '',
    String method = '',
  }) async {
    try {
      final d = await _actions.call(createFn, {
        'kind': kind,
        'id': id,
        if (method.trim().isNotEmpty) 'method': method.trim(),
        if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        'meta': {'returnUrl': '$returnBase?kind=$kind&id=$id'},
      });
      final pid = (d['paymentId'] ?? d['id'] ?? '').toString();
      final url = (d['checkoutUrl'] ?? d['url'] ?? '').toString();
      if (pid.isEmpty || url.isEmpty) return null;
      return PaymentIntent(paymentId: pid, checkoutUrl: url, expiresAtMs: _ms(d['expiresAt']));
    } catch (_) {
      return null;
    }
  }

  /// بيفتح صفحة الدفع في المتصفح الخارجي.
  Future<bool> openCheckout(PaymentIntent intent) async {
    try {
      return await launchUrl(Uri.parse(intent.checkoutUrl), mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// استعلام حالة العملية من السيرفر (المصدر الوحيد للحقيقة).
  Future<PaymentStatus> status(String paymentId) async {
    if (paymentId.isEmpty) return PaymentStatus.failed;
    try {
      final d = await _actions.call(statusFn, {'paymentId': paymentId});
      switch ((d['status'] ?? '').toString()) {
        case 'paid':
        case 'settled':
        case 'success':
          return PaymentStatus.paid;
        case 'failed':
        case 'rejected':
        case 'cancelled':
        case 'refunded':
          return PaymentStatus.failed;
        case 'expired':
          return PaymentStatus.expired;
        default:
          return PaymentStatus.pending;
      }
    } catch (_) {
      return PaymentStatus.pending;
    }
  }


  /// شحن المحفظة: `createWalletTopup({amount})` → `checkoutUrl`.
  Future<String> createTopup(num amount) async {
    try {
      final d = await _actions.call('createWalletTopup', {'amount': amount});
      return (d['checkoutUrl'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  /// الدفع من الرصيد: `payFromWallet({service, refId, meta?})`.
  /// بيرمي رسالة السيرفر العربية لو رجع failed-precondition.
  Future<Map<String, dynamic>> payFromWallet({
    required String service,
    required String refId,
    Map<String, dynamic>? meta,
  }) =>
      _actions.call('payFromWallet', {
        'service': service,
        'refId': refId,
        if (meta != null && meta.isNotEmpty) 'meta': meta,
      });

  /// بتفضل تستعلم لحد ما العملية تحسم أو الوقت يخلص.
  Future<PaymentStatus> waitFor(
    String paymentId, {
    void Function(PaymentStatus)? onTick,
  }) async {
    final end = DateTime.now().add(pollTimeout);
    var last = PaymentStatus.pending;
    while (DateTime.now().isBefore(end)) {
      last = await status(paymentId);
      onTick?.call(last);
      if (last != PaymentStatus.pending) return last;
      await Future<void>.delayed(pollEvery);
    }
    return last;
  }
}
