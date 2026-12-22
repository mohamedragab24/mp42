import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import 'api_functions.dart';
import 'device_fingerprint.dart';

class DeviceChangeService {
  static Future<Map<String, dynamic>> status() => _request('/api/devices/me');

  static Future<Map<String, dynamic>> submit(String reason) async {
    final current = await DeviceFingerprint.get();
    if (current.fingerprint.isEmpty) throw StateError('Device fingerprint not available');
    return _request('/api/devices/change-request', payload: {
      'newFingerprint': current.fingerprint,
      'newPlatform': current.platform,
      'newDeviceLabel': current.label,
      'reason': reason,
    });
  }

  static Future<Map<String, dynamic>> _request(String path, {Map<String, String>? payload}) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) throw StateError('No authenticated user');
    final uri = Uri.parse('${HttpsCallable.baseUrl}$path');
    final headers = {
      'Authorization': 'Bearer $token',
      ...await DeviceFingerprint.headers(),
      if (payload != null) 'Content-Type': 'application/json',
    };
    final response = await (payload == null
        ? http.get(uri, headers: headers)
        : http.post(uri, headers: headers, body: jsonEncode(payload)))
        .timeout(const Duration(seconds: 20));
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map<String, dynamic>) throw const FormatException('Invalid device response');
    if (response.statusCode >= 300 && body['error'] != 'CHANGE_LIMIT') {
      throw StateError('Device request failed: ${response.statusCode}');
    }
    return body;
  }

  static String date(dynamic value, {bool withTime = false}) {
    final parsed = DateTime.tryParse('${value ?? ''}')?.toLocal();
    if (parsed == null) return 'غير معروف';
    return withTime ? DateFormat.yMMMd('ar').add_jm().format(parsed) : DateFormat.yMMMd('ar').format(parsed);
  }
}
