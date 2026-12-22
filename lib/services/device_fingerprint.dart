import 'dart:convert';
import 'dart:io' show Platform;

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';

/// بصمة الجهاز (ملف ٢ §5.1): sha256(ANDROID_ID + Build.MODEL + Build.MANUFACTURER).
/// السيرفر بيخزن الـ hash بس، والتطبيق مش بيبعت المعرف الخام ولا الـ serial.
/// على أندرويد ٨+ الـ ANDROID_ID مربوط بمفتاح توقيع التطبيق، فمش بيتغير مع إعادة التثبيت.
class DeviceFingerprint {
  static ({String fingerprint, String label})? _cache;

  static Future<({String fingerprint, String label})> get() async {
    final hit = _cache;
    if (hit != null) return hit;
    var raw = '';
    var label = 'جهاز';
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        raw = '${a.id}|${a.model}|${a.manufacturer}';
        label = '${a.manufacturer} ${a.model}'.trim();
      } else if (Platform.isIOS) {
        final i = await info.iosInfo;
        raw = '${i.identifierForVendor ?? ''}|${i.utsname.machine}';
        label = i.utsname.machine;
      }
    } catch (_) {}
    final fp = raw.isEmpty ? '' : sha256.convert(utf8.encode(raw)).toString();
    final out = (fingerprint: fp, label: label.isEmpty ? 'جهاز' : label);
    _cache = out;
    return out;
  }

  /// الهيدرين اللي بيتبعتوا مع كل نداء للتطبيق؛ السيرفر بيرفض الجهاز التاني بـ DEVICE_MISMATCH.
  static Future<Map<String, String>> headers() async {
    final f = await get();
    if (f.fingerprint.isEmpty) return const {};
    return {'x-device-fingerprint': f.fingerprint, 'x-device-label': f.label};
  }
}
