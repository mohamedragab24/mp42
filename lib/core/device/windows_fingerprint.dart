import 'dart:convert';
import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// فهمت — تطبيق سطح المكتب (ملف ٣ §6.1)
/// بصمة الجهاز على ويندوز = sha256(MachineGuid من الريجستري + GUID بيعمله التطبيق في HKCU).
/// بتفضل ثابتة مع إعادة التشغيل وتحديثات ويندوز وتغيير الهارد ديسك، وبتتغيّر مع
/// إعادة تثبيت ويندوز من الأول. السيرفر بيخزن الـ hash بس.

const String _appKey = r'Software\Fahmt\Desktop';

String? _readString(String subKey, String valueName) {
  final root = HKEY_CURRENT_USER;
  final key = subKey;
  final name = valueName;
  final size = calloc<Uint32>()..value = 512;
  final buffer = calloc<Uint16>(512);
  try {
    final status = RegGetValue(
      root,
      TEXT(key),
      TEXT(name),
      RRF_RT_REG_SZ,
      nullptr,
      buffer,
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

String? _machineGuid() {
  // HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid — ثابت مع تحديثات ويندوز.
  final size = calloc<Uint32>()..value = 512;
  final buffer = calloc<Uint16>(512);
  try {
    final status = RegGetValue(
      HKEY_LOCAL_MACHINE,
      TEXT(r'SOFTWARE\Microsoft\Cryptography'),
      TEXT('MachineGuid'),
      RRF_RT_REG_SZ | RRF_RT_REG_WOW64_64KEY,
      nullptr,
      buffer,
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

/// GUID التطبيق في HKCU — بيتعمل أول مرة وبيفضل زي ما هو مع إعادة التثبيت.
String _appGuid() {
  final existing = _readString(_appKey, 'DeviceGuid');
  if (existing != null) return existing;
  final generated = '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}-${Platform.operatingSystemVersion.hashCode.toRadixString(16)}';
  try {
    final key = calloc<IntPtr>();
    final created = RegCreateKeyEx(
      HKEY_CURRENT_USER,
      TEXT(_appKey),
      0,
      nullptr,
      REG_OPTION_NON_VOLATILE,
      KEY_WRITE,
      nullptr,
      key,
      nullptr,
    );
    if (created == ERROR_SUCCESS) {
      final data = TEXT(generated);
      RegSetValueEx(key.value, TEXT('DeviceGuid'), 0, REG_SZ, data.cast<Uint8>(), (generated.length + 1) * 2);
      RegCloseKey(key.value);
    }
    free(key);
  } catch (_) {}
  return generated;
}

/// بصمة الجهاز (hash فقط) + اسم يظهر للمستخدم.
({String fingerprint, String label, String platform, String os}) windowsDevice() {
  final guid = _machineGuid() ?? '';
  final app = _appGuid();
  final raw = '$guid|$app';
  final fp = raw.trim() == '|' ? '' : sha256.convert(utf8.encode(raw)).toString();
  return (fingerprint: fp, label: 'Windows PC', platform: 'windows', os: 'Windows');
}
