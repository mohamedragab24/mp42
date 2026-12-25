import 'dart:io';

import 'package:http/http.dart' as http;

import 'desktop_api_service.dart';
import 'payment_receipt_service.dart';

/// رفع إيصال الدفع على ويندوز (W-18 / W-15).
///
/// [PaymentReceiptService] بينادي FirebaseFunctions مباشرة، وده مالوش تنفيذ على
/// ويندوز، فبنكرر نفس الخطوات عبر جسر REST: رابط رفع مؤقت → PUT للصورة →
/// attachPaymentReceipt. مفيش أي تأكيد للدفع من العميل — الحالة بتيجي من السيرفر.
class DesktopReceiptService {
  DesktopReceiptService._();
  static final DesktopReceiptService instance = DesktopReceiptService._();

  /// يختار صورة إيصال من الجهاز (نفس منتقي الموبايل ونفس حدود الحجم).
  Future<PickedReceipt?> pick() => PaymentReceiptService.instance.pick();

  Future<ReceiptResult> upload(String paymentId, PickedReceipt r) async {
    final api = DesktopApiService();
    if (!r.contentType.startsWith('image/')) {
      return const ReceiptResult(uploaded: false, error: PaymentReceiptService.notImageText);
    }
    if (r.bytes.isEmpty || r.bytes.length > PaymentReceiptService.maxBytes) {
      return const ReceiptResult(uploaded: false, error: 'الحد الأقصى لحجم الإيصال 8 ميجا');
    }
    try {
      final up = await api.call('createPaymentReceiptUploadUrl', {
        'paymentId': paymentId,
        'fileName': r.name,
        'contentType': r.contentType,
        'size': r.bytes.length,
      });
      final url = (up['url'] ?? '').toString();
      final key = (up['key'] ?? '').toString();
      final ct = (up['contentType'] ?? r.contentType).toString();
      if (url.isEmpty || key.isEmpty) {
        return const ReceiptResult(uploaded: false, error: 'تعذر تجهيز رفع الإيصال، حاول مرة أخرى');
      }
      final put = await http
          .put(Uri.parse(url), headers: {'Content-Type': ct}, body: r.bytes)
          .timeout(const Duration(minutes: 2));
      if (put.statusCode < 200 || put.statusCode >= 300) {
        return const ReceiptResult(uploaded: false, error: 'تعذر رفع صورة الإيصال، حاول مرة أخرى');
      }
      final d = await api.call('attachPaymentReceipt', {
        'paymentId': paymentId,
        'key': key,
        'fileName': r.name,
        'contentType': ct,
        'size': r.bytes.length,
      });
      final count = d['receiptCount'];
      return ReceiptResult(
        uploaded: true,
        receiptStatus: (d['receiptStatus'] ?? '').toString(),
        paymentStatus: (d['paymentStatus'] ?? '').toString(),
        message: (d['message'] ?? '').toString(),
        receiptCount: count is num ? count.toInt() : 0,
      );
    } on DesktopApiException catch (e) {
      return ReceiptResult(uploaded: false, error: e.message);
    } catch (_) {
      return const ReceiptResult(uploaded: false, error: 'تعذر إرسال الإيصال، تأكد من الاتصال وحاول مرة أخرى');
    }
  }

  /// PUT مباشر لأي رابط رفع موقّع (بيستخدمه شحن المحفظة كمان).
  Future<void> uploadRaw(String url, String contentType, List<int> bytes) async {
    final res = await http
        .put(Uri.parse(url), headers: {'Content-Type': contentType}, body: bytes)
        .timeout(const Duration(minutes: 2));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('تعذر رفع الملف (${res.statusCode})');
    }
  }

  /// حالة الدفع من السيرفر (مصدر الحقيقة الوحيد).
  Future<PaymentStatusInfo> checkPaymentStatus(String paymentId) async {
    final d = await DesktopApiService().call('checkPaymentStatus', {'paymentId': paymentId});
    return PaymentStatusInfo(
      status: (d['status'] ?? '').toString(),
      needsReceipt: d['needsReceipt'] == true,
      receiptIssue: (d['receiptIssue'] ?? '').toString(),
      rejectReason: (d['rejectReason'] ?? '').toString(),
      rejectNote: (d['rejectNote'] ?? '').toString(),
    );
  }

  /// صورة إيصال من مسار على الجهاز (للاختبار/المشاركة).
  static PickedReceipt? fromFile(String path) {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final bytes = f.readAsBytesSync();
      final name = path.split(Platform.pathSeparator).last;
      final ext = name.toLowerCase().split('.').last;
      final ct = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
      return PickedReceipt(name: name, contentType: ct, bytes: bytes);
    } catch (_) {
      return null;
    }
  }
}
