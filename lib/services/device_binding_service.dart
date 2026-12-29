import 'dart:convert';
import 'dart:io' show Platform;

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint, kIsWeb;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/device/windows_fingerprint.dart';

/// بند 5.2 (ربط الجهاز): بصمة الجهاز = sha256(ANDROID_ID + اسم الحزمة)،
/// بتتحفظ محليًا (SharedPreferences) وبتتبعت مع كل طلب في الهيدرين
/// X-Device-Hash و X-Device-Platform. الحساب الواحد على جهاز واحد بس،
/// وأي جهاز تاني بياخد device-mismatch من السيرفر.
class DeviceBindingService {
  /// بند 5.4: السيرفر رفض الطلب بـdevice-mismatch → الإشارة دي بتترفع،
  /// وHomeShell بيفتح شاشة حجب الجهاز فورًا.
  static final ValueNotifier<bool> lockedSignal = ValueNotifier<bool>(false);

  static const _kHash = 'fahemt_device_hash_v1';
  static String _cached = '';

  static String get _platformTag {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isWindows) return 'windows';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }

  /// البصمة: sha256(ANDROID_ID + اسم الحزمة) على أندرويد.
  /// على ويندوز: نفس بصمة القفل الحالية (MachineGuid + GUID التطبيق).
  static Future<String> hash() async {
    if (_cached.isNotEmpty) return _cached;
    try {
      final sp = await SharedPreferences.getInstance();
      final saved = sp.getString(_kHash) ?? '';
      if (saved.isNotEmpty) {
        _cached = saved;
        return saved;
      }
    } catch (_) {}
    String raw = '';
    try {
      if (Platform.isAndroid) {
        final info = await DeviceInfoPlugin().androidInfo;
        final pkg = (await PackageInfo.fromPlatform()).packageName;
        raw = '${info.id}|${info.androidId ?? ''}|$pkg';
      } else if (Platform.isWindows) {
        raw = windowsDevice().fingerprint;
      } else if (Platform.isIOS) {
        final i = await DeviceInfoPlugin().iosInfo;
        raw = 'ios|${i.identifierForVendor ?? ''}';
      }
    } catch (e) {
      debugPrint('DeviceBinding hash failed: $e');
    }
    if (raw.isEmpty) return '';
    final value = sha256.convert(utf8.encode(raw)).toString();
    _cached = value;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kHash, value);
    } catch (_) {}
    return value;
  }

  static Future<String> platform() async => _platformTag;

  /// الهيدرين اللي بيتبعتوا مع كل طلب للسيرفر.
  static Future<Map<String, String>> headers() async {
    final h = <String, String>{'X-Device-Platform': _platformTag};
    final value = await DeviceBindingService.hash();
    if (value.isNotEmpty) h['X-Device-Hash'] = value;
    return h;
  }
}
