import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/payment_status_screen.dart';
import 'api_functions.dart';

/// بوابة الدفع الموحّدة (باي موب) — التطبيق بيستهلكها ومابيبنيش بوابة.
///
/// العقد (من وكيل الدفع):
///   createPaymentIntent {kind, id, meta?, method?, phone?}
///     -> {paymentId, checkoutUrl, expiresAt, amountEgp, currency, orderNumber, kind, id}
///     وفشل: {code, message}، و`provider-unavailable` = «الدفع غير متاح حاليًا».
///   getPaymentStatus {paymentId}
///     -> {status: pending|paid|failed|expired|refunded, kind, id, amountEgp, paidAtMs, entitlement}
/// المبلغ بيتحدد على السيرفر — التطبيق مابيبعتش أي مبلغ.
class PaymentIntent {
  final String paymentId;
  final String checkoutUrl;
  final num? amountEgp;
  final String orderNumber;
  const PaymentIntent({
    required this.paymentId,
    required this.checkoutUrl,
    this.amountEgp,
    this.orderNumber = '',
  });
  bool get ready => paymentId.isNotEmpty && checkoutUrl.isNotEmpty;
}

enum PaymentState { pending, paid, failed, expired, refunded, unknown }

class PaymentStatus {
  final PaymentState state;
  final num? amountEgp;
  final String raw;
  const PaymentStatus({required this.state, this.amountEgp, this.raw = ''});
  bool get finalState =>
      state == PaymentState.paid ||
      state == PaymentState.failed ||
      state == PaymentState.expired ||
      state == PaymentState.refunded;
  bool get success => state == PaymentState.paid;
}

/// شحن المحفظة: createWalletTopup {amount} -> checkoutUrl، والرصيد بيتأكد من getMyWallet.
class WalletTopup {
  final String paymentId;
  final String checkoutUrl;
  final String orderNumber;
  final num? amount;
  final String currency;
  const WalletTopup({
    required this.paymentId,
    required this.checkoutUrl,
    this.orderNumber = '',
    this.amount,
    this.currency = 'EGP',
  });
  bool get ready => paymentId.isNotEmpty && checkoutUrl.isNotEmpty;
}

class PaymentUnavailableException implements Exception {
  final String message;
  const PaymentUnavailableException(this.message);
  @override
  String toString() => message;
}

class PaymentCheckoutService {
  PaymentCheckoutService._();
  static final PaymentCheckoutService instance = PaymentCheckoutService._();

  static const String createCallable = 'createPaymentIntent';
  static const String statusCallable = 'getPaymentStatus';
  // عقد المحفظة (من السيرفر): getMyWallet / createWalletTopup / payFromWallet.
  static const String walletCallable = 'getMyWallet';
  static const String topupCallable = 'createWalletTopup';
  static const String payFromWalletCallable = 'payFromWallet';

  // أنواع الدفع المعتمدة.
  static const String kindCourse = 'course';
  static const String kindIstifham = 'istifham';
  static const String kindGroupTier = 'group_tier';
  static const String kindGroupPlan = 'group_plan';
  static const String kindStorageAddon = 'storage_addon';

  static const String unavailableText = 'الدفع غير متاح حاليًا';

  Future<PaymentIntent> create({
    required String kind,
    required String id,
    Map<String, dynamic>? meta,
    String? method,
    String? phone,
  }) async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(createCallable)
          .call<Map<String, dynamic>>({
        'kind': kind,
        'id': id,
        if (meta != null && meta.isNotEmpty) 'meta': meta,
        if (method != null && method.isNotEmpty) 'method': method,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
      });
      final d = res.data;
      return PaymentIntent(
        paymentId: (d['paymentId'] ?? '').toString(),
        checkoutUrl: (d['checkoutUrl'] ?? '').toString(),
        amountEgp: d['amountEgp'] is num ? d['amountEgp'] as num : null,
        orderNumber: (d['orderNumber'] ?? '').toString(),
      );
    } on FirebaseFunctionsException catch (e) {
      final details = e.details;
      final code = details is Map ? (details['code'] ?? '').toString() : '';
      if (e.code == 'provider-unavailable' || code == 'provider-unavailable') {
        throw const PaymentUnavailableException(unavailableText);
      }
      rethrow;
    }
  }

  Future<PaymentStatus> status(String paymentId) async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(statusCallable)
          .call<Map<String, dynamic>>({'paymentId': paymentId});
      final d = res.data;
      final raw = (d['status'] ?? '').toString().toLowerCase();
      final state = switch (raw) {
        'paid' || 'success' || 'succeeded' => PaymentState.paid,
        'failed' || 'declined' => PaymentState.failed,
        'expired' => PaymentState.expired,
        'refunded' => PaymentState.refunded,
        'pending' || 'processing' || 'initiated' => PaymentState.pending,
        _ => PaymentState.unknown,
      };
      return PaymentStatus(
        state: state,
        amountEgp: d['amountEgp'] is num ? d['amountEgp'] as num : null,
        raw: raw,
      );
    } catch (e) {
      debugPrint('payment status failed: $e');
      return const PaymentStatus(state: PaymentState.unknown);
    }
  }

  /// رصيد المحفظة من `getMyWallet` (بيرجع null لو الخدمة مش متاحة).
  Future<num?> walletBalance() async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(walletCallable)
          .call<Map<String, dynamic>>({});
      final d = res.data;
      final b = d['balance'] ?? (d['wallet'] is Map ? (d['wallet'] as Map)['balance'] : null);
      return b is num ? b : (b == null ? null : num.tryParse(b.toString()));
    } catch (e) {
      debugPrint('wallet balance failed: $e');
      return null;
    }
  }

  /// شحن المحفظة عبر باي موب: `createWalletTopup {amount}` -> checkoutUrl.
  Future<WalletTopup> createWalletTopup(num amount) async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(topupCallable)
          .call<Map<String, dynamic>>({'amount': amount});
      final d = res.data;
      return WalletTopup(
        paymentId: (d['paymentId'] ?? '').toString(),
        checkoutUrl: (d['checkoutUrl'] ?? '').toString(),
        orderNumber: (d['orderNumber'] ?? '').toString(),
        amount: d['amount'] is num ? d['amount'] as num : null,
        currency: (d['currency'] ?? 'EGP').toString(),
      );
    } on FirebaseFunctionsException catch (e) {
      final details = e.details;
      final code = details is Map ? (details['code'] ?? '').toString() : '';
      if (e.code == 'provider-unavailable' || code == 'provider-unavailable') {
        throw const PaymentUnavailableException(unavailableText);
      }
      rethrow;
    }
  }

  /// الدفع من رصيد المحفظة: `payFromWallet {service, refId, meta?}`.
  /// بيرجع الرصيد الجديد، أو null لو العملية ما تمّتش. أخطاء `failed-precondition`
  /// بترجع رسالة عربية جاهزة من السيرفر.
  Future<num?> payFromWallet({
    required String service,
    required String refId,
    Map<String, dynamic>? meta,
  }) async {
    final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable(payFromWalletCallable)
        .call<Map<String, dynamic>>({
      'service': service,
      'refId': refId,
      if (meta != null && meta.isNotEmpty) 'meta': meta,
    });
    final d = res.data;
    if (d['ok'] == false) return null;
    final b = d['balance'];
    return b is num ? b : num.tryParse('${b ?? ''}');
  }

  /// يفتح checkout المزوّد في المتصفح، وبعد الرجوع بيعرض شاشة الحالة
  /// (اللي بتستعلم من السيرفر). بيرجع true لو الدفع اتأكد.
  Future<bool> run(
    BuildContext context, {
    required String kind,
    required String id,
    Map<String, dynamic>? meta,
    String? method,
    String? phone,
    String title = 'إتمام الدفع',
  }) async {
    PaymentIntent intent;
    try {
      intent = await create(kind: kind, id: id, meta: meta, method: method, phone: phone);
    } on PaymentUnavailableException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
      return false;
    } on FirebaseFunctionsException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text((e.message ?? '').trim().isEmpty ? 'تعذر بدء الدفع (${e.code})' : e.message!.trim())),
        );
      }
      return false;
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر بدء الدفع')));
      }
      return false;
    }
    if (!intent.ready) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(unavailableText)));
      }
      return false;
    }
    try {
      final ok = await launchUrl(Uri.parse(intent.checkoutUrl), mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('launch failed');
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الدفع — جرّب تاني')),
        );
      }
      return false;
    }
    if (!context.mounted) return false;
    final paid = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => PaymentStatusScreen(paymentId: intent.paymentId, title: title)),
    );
    return paid == true;
  }
}
