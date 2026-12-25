import 'dart:convert';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// فهمت — تطبيق سطح المكتب (ملف ٣ §6.1 / W-38)
/// بصمة الجهاز على ويندوز = sha256(MachineGuid من الريجستري + GUID بيعمله التطبيق في HKCU).
/// بتفضل ثابتة مع إعادة التشغيل وتحديثات ويندوز وتغيير الهارد ديسك، وبتتغيّر مع
/// إعادة تثبيت ويندوز من الأول. السيرفر بيخزن الـ hash بس.

const String _appKey = r'Software\Fahmt\Desktop';
const String _guidValue = 'DeviceGuid';

String? _readString(int root, String subKey, String valueName) {
  const maxChars = 512;
  final size = calloc<Uint32>()..value = maxChars * 2;
  final buffer = calloc<Uint16>(maxChars);
  try {
    final status = RegGetValue(
      root,
      TEXT(subKey),
      TEXT(valueName),
      RRF_RT_REG_SZ,
      nullptr,
      buffer.cast<Void>(),
      size,
    );
    if (status != ERROR_SUCCESS) return null;
    final text = buffer.cast<Utf16>().toDartString();
    return text.isEmpty ? null : text;
  } finally {
    free(size);
    free(buffer);
  }
}

/// HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid — ثابت مع تحديثات ويندوز.
String? _machineGuid() =>
    _readString(HKEY_LOCAL_MACHINE, r'SOFTWARE\Microsoft\Cryptography', 'MachineGuid');

String _newGuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  String hex(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${hex(0)}${hex(1)}${hex(2)}${hex(3)}-${hex(4)}${hex(5)}-'
      '${hex(6)}${hex(7)}-${hex(8)}${hex(9)}-'
      '${hex(10)}${hex(11)}${hex(12)}${hex(13)}${hex(14)}${hex(15)}';
}

/// GUID التطبيق في HKCU — بيتعمل أول مرة وبيفضل زي ما هو مع إعادة التثبيت.
String _appGuid() {
  final existing = _readString(HKEY_CURRENT_USER, _appKey, _guidValue);
  if (existing != null) return existing;
  final generated = _newGuid();
  final key = calloc<IntPtr>();
  try {
    // 0 = REG_OPTION_NON_VOLATILE (مفيش ثابت مصدَّر في win32 للحالة دي).
    final created = RegCreateKeyEx(
      HKEY_CURRENT_USER,
      TEXT(_appKey),
      0,
      nullptr,
      0,
      KEY_READ | KEY_WRITE,
      nullptr,
      key,
      nullptr,
    );
    if (created == ERROR_SUCCESS) {
      final data = TEXT(generated);
      RegSetValueEx(
        key.value,
        TEXT(_guidValue),
        0,
        REG_SZ,
        data.cast<Uint8>(),
        (generated.length + 1) * 2,
      );
      RegCloseKey(key.value);
    }
  } catch (_) {
    // فشل الكتابة مش مشكلة: البصمة بتتحسب من القيمة المؤقتة وهتتغيّر مع التشغيل الجاي.
  } finally {
    free(key);
  }
  return generated;
}

/// بصمة الجهاز (hash فقط) + اسم يظهر للمستخدم.
({String fingerprint, String label, String platform, String os}) windowsDevice() {
  if (!Platform.isWindows) {
    return (fingerprint: '', label: 'جهاز', platform: Platform.operatingSystem, os: Platform.operatingSystemVersion);
  }
  final guid = _machineGuid() ?? '';
  final app = _appGuid();
  final raw = '$guid|$app';
  final fp = raw.trim() == '|' ? '' : sha256.convert(utf8.encode(raw)).toString();
  return (fingerprint: fp, label: 'Windows PC', platform: 'windows', os: 'Windows');
}
