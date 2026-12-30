import 'dart:io';

import 'package:http/http.dart' as http;

import 'desktop_api_service.dart';

/// رفع تسجيل الجلسة من سطح المكتب إلى R2 (ملف ٣ — §6.2).
///
/// الترتيب المنصوص عليه: `createDesktopRecordingUpload` → PUT على الرابط الموقّع
/// → `confirmDesktopRecording`. لو الـPUT فشل بننده confirm برضه عشان السيرفر
/// يسجّل الحالة `needsReview` بدل ما التسجيل يضيع.
class DesktopRecordingUpload {
  DesktopRecordingUpload._();

  static Future<bool> upload({
    required File file,
    required int durationMs,
    String requestId = '',
    String groupId = '',
    String sessionId = '',
  }) async {
    if (!await file.exists()) return false;
    final api = DesktopApiService();
    final selector = <String, dynamic>{
      if (requestId.isNotEmpty) 'requestId': requestId,
      if (groupId.isNotEmpty) 'groupId': groupId,
      if (sessionId.isNotEmpty) 'sessionId': sessionId,
    };
    if (selector.isEmpty) return false;

    final size = await file.length();
    String r2Key = '';
    var uploaded = false;
    try {
      final r = await api.call('createDesktopRecordingUpload', {
        ...selector,
        'contentType': 'video/mp4',
        'size': size,
      });
      final url = (r['uploadUrl'] ?? '').toString();
      r2Key = (r['r2Key'] ?? '').toString();
      if (url.isEmpty || r2Key.isEmpty) return false;
      final put = await http
          .put(Uri.parse(url), headers: const {'Content-Type': 'video/mp4'}, body: await file.readAsBytes())
          .timeout(const Duration(minutes: 10));
      uploaded = put.statusCode >= 200 && put.statusCode < 300;
    } catch (_) {
      uploaded = false;
    }

    try {
      await api.call('confirmDesktopRecording', {
        ...selector,
        if (r2Key.isNotEmpty) 'r2Key': r2Key,
        'durationMs': durationMs,
        'sizeBytes': size,
      });
    } catch (_) {
      // التأكيد بيفشل برضه لو الرفع ما تمّش — السيرفر بيحتفظ بالحالة للمراجعة.
    }
    return uploaded;
  }
}
