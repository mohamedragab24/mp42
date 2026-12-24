import 'dart:convert';

import 'package:http/http.dart' as http;

import 'rest_auth_service.dart';

/// بيانات التطبيق على ويندوز بتيجي من دوال السيرفر (onCall) مش من Firestore مباشرة،
/// لأن حزم firebase_auth/cloud_firestore مالهاش تنفيذ على ويندوز.
///
/// نفس مسار الـcallables اللي بيستخدمه الويب: POST /api/fn/<name> مع
/// Authorization: Bearer <idToken> وجسم {"data": {...}}.
class DesktopApiService {
  DesktopApiService({String? baseUrl, http.Client? client})
      : _baseUrl = baseUrl ?? 'https://www.fahemt.online',
        _client = client ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  Future<Map<String, dynamic>> _call(String name, String idToken, [Map<String, dynamic>? data]) async {
    final res = await _client
        .post(
          Uri.parse('$_baseUrl/api/fn/$name'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({'data': data ?? const <String, dynamic>{}}),
        )
        .timeout(const Duration(seconds: 25));

    Map<String, dynamic> body;
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw DesktopApiException('رد غير مفهوم من السيرفر (${res.statusCode})');
    }

    if (res.statusCode != 200) {
      final err = body['error'];
      final message = err is Map ? (err['message'] ?? '') : '';
      throw DesktopApiException(
        message.toString().isEmpty ? 'تعذّر تحميل بياناتك (${res.statusCode})' : message.toString(),
      );
    }
    // الجسر /api/fn بيرجّع {"data": ...} (شكل firebase functions)، وبعض المسارات
    // بترجّع {"result": ...}. بنقبل الاتنين، وإلا كل القوايم كانت بتطلع فاضية.
    for (final key in const ['result', 'data']) {
      final v = body[key];
      if (v is Map<String, dynamic>) return v;
      if (v is Map) return Map<String, dynamic>.from(v);
    }
    return body;
  }

  /// ملخص الحساب + الكورسات المشتراة (بيتحقق من التوكن على السيرفر).
  Future<Map<String, dynamic>> bootstrap(String idToken) =>
      _call('desktopBootstrap', idToken);

  /// كورس واحد بدروسه — بيرفض لو مفيش شراء ساري.
  Future<Map<String, dynamic>> course(String idToken, String courseId) =>
      _call('desktopCourse', idToken, {'courseId': courseId});

  /// توكن صالح من الجلسة المحفوظة (بيتجدّد لوحده لو انتهى).
  Future<String> token() async {
    final h = await RestAuthService().authHeaders();
    return (h['Authorization'] ?? '').replaceFirst('Bearer ', '');
  }

  /// بيانات تابات سطح المكتب: courses / groups / istifhams (أو all).
  Future<Map<String, dynamic>> feed({String section = 'all'}) async =>
      _call('desktopFeed', await token(), {'section': section});

  /// المفهمين — نفس دالة السيرفر اللي بيستخدمها الموبايل والويب.
  Future<Map<String, dynamic>> publicProfiles({String role = 'mufhem'}) async =>
      _call('getPublicProfiles', await token(), {'role': role});
}

class DesktopApiException implements Exception {
  DesktopApiException(this.message);
  final String message;
  @override
  String toString() => message;
}
