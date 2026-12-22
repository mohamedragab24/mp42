import 'dart:convert';
import 'dart:io' show Platform;

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';

/// بصمة الجهاز (ملف ٢ §5.1): sha256(ANDROID_ID + Build.MODEL + Build.MANUFACTURER).
/// السيرفر بيخزن الـ hash بس، والتطبيق مش بيبعت المعرف الخام ولا الـ serial.
/// على أندرويد ٨+ الـ ANDROID_ID مربوط بمفتاح توقيع التطبيق، فمش بيتغير مع إعادة التثبيت.
class DeviceFingerprint {
  static ({String fingerprint, String label, String platform, String os})? _cache;

  static Future<({String fingerprint, String label, String platform, String os})> get() async {
    final hit = _cache;
    if (hit != null) return hit;
    var raw = '';
    var label = 'جهاز';
    var platform = 'android';
    var os = '';
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        raw = '${a.id}|${a.model}|${a.manufacturer}';
        label = '${a.manufacturer} ${a.model}'.trim();
        platform = 'android';
        os = 'Android ${a.version.release}';
      } else if (Platform.isIOS) {
        final i = await info.iosInfo;
        raw = '${i.identifierForVendor ?? ''}|${i.utsname.machine}';
        label = i.utsname.machine;
        platform = 'ios';
        os = 'iOS ${i.systemVersion}';
      }
    } catch (_) {}
    final fp = raw.isEmpty ? '' : sha256.convert(utf8.encode(raw)).toString();
    final out = (fingerprint: fp, label: label.isEmpty ? 'جهاز' : label, platform: platform, os: os);
    _cache = out;
    return out;
  }

  /// الهيدرين اللي بيتبعتوا مع كل نداء للتطبيق؛ السيرفر بيرفض الجهاز التاني بـ DEVICE_MISMATCH.
  static Future<Map<String, String>> headers() async {
    final f = await get();
    if (f.fingerprint.isEmpty) return const {};
    return {
      'x-device-fingerprint': f.fingerprint,
      'x-device-label': f.label,
      // السيرفر بيرفض أي طلب من غير المنصة (DEVICE_ID_REQUIRED)، والمنصة هي اللي بتحدد سطح التشغيل
      'x-device-platform': f.platform,
      if (f.os.isNotEmpty) 'x-device-os': f.os,
    };
  }
}
