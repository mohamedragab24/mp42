// توكن Agora على ويندوز: نفس Cloudflare Worker اللي الموبايل بيستخدمه، بس
// بالتوكن بتاع جلسة ويندوز (اللي هو Firebase ID token من تسجيل الدخول عبر REST).
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'desktop_api_service.dart';

class DesktopAgoraService {
  DesktopAgoraService._();
  static final DesktopAgoraService instance = DesktopAgoraService._();

  static const String workerUrl = 'https://fahmny-agora.mohamedragabewiess.workers.dev';

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    final idToken = await DesktopApiService().token();
    final res = await http
        .post(
          Uri.parse('$workerUrl$path'),
          headers: {'Authorization': 'Bearer $idToken', 'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
    Map<String, dynamic> data = {};
    try {
      final d = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (d is Map<String, dynamic>) data = d;
    } catch (_) {}
    if (res.statusCode != 200) {
      final err = data['error'];
      final msg = err is Map ? (err['message'] ?? '').toString() : '';
      throw Exception(msg.isNotEmpty ? msg : 'تعذّر إصدار توكن الاجتماع (HTTP ${res.statusCode})');
    }
    return data;
  }

  Future<Map<String, dynamic>> groupToken(String groupId, String sessionId) =>
      _post('/group', {'groupId': groupId, 'sessionId': sessionId});

  Future<Map<String, dynamic>> meetingToken(String requestId) =>
      _post('/meeting', {'requestId': requestId});
}
