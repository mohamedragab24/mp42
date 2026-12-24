import 'dart:io';

import 'package:crypto/crypto.dart';

/// نتيجة التحقق من ملف التحديث قبل التثبيت.
class UpdateVerifyResult {
  final bool ok;
  final String? reason;
  final String actualSha256;

  const UpdateVerifyResult(this.ok, {this.reason, this.actualSha256 = ''});
}

/// التحقق من ملف التحديث المنزّل قبل تشغيله/تثبيته:
/// الحجم الأول، وبعد كده sha256 لو مستند التحديث فيه بصمة.
/// لو المستند مفيهوش sha256 (مستندات قديمة) بنتحقق من الحجم بس.
class UpdateVerifier {
  UpdateVerifier._();

  static Future<String> sha256OfFile(String path) async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString();
  }

  static Future<UpdateVerifyResult> verify({
    required String path,
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    try {
      final f = File(path);
      if (!await f.exists()) {
        return const UpdateVerifyResult(false, reason: 'ملف التحديث مش موجود');
      }
      if (expectedSize > 0) {
        final len = await f.length();
        if (len != expectedSize) {
          return UpdateVerifyResult(
            false,
            reason: 'حجم الملف مش مطابق (${len} بدل $expectedSize بايت)',
          );
        }
      }
      final want = expectedSha256.trim().toLowerCase().replaceFirst('sha256:', '');
      if (want.isEmpty) return const UpdateVerifyResult(true);
      final got = await sha256OfFile(path);
      if (got.toLowerCase() != want) {
        return UpdateVerifyResult(false, reason: 'بصمة الملف (sha256) مش مطابقة', actualSha256: got);
      }
      return UpdateVerifyResult(true, actualSha256: got);
    } catch (e) {
      return UpdateVerifyResult(false, reason: 'تعذر التحقق من الملف: $e');
    }
  }
}
