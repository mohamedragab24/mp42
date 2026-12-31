import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'dpapi.dart';

/// A-05: تغليف مفتاح الخزنة (المفتاح اللي بيقفل ملف التحميل).
///
/// المفتاح العشوائي لكل ملف بيتغلّف بمفتاح الجهاز قبل ما يتكتب في رأس الملف:
///  - ويندوز: DPAPI (مربوط بحساب ويندوز على الجهاز ده) — زي ما كان.
///  - أندرويد: مفتاح AES-256 جوه AndroidKeyStore (عبر قناة أصلية
///    `fahmt/vault_key`)، فنسخ الملف لجهاز تاني ما بيفكّش.
/// لو مفيش حماية متاحة، `available` بترجع false والخزنة ما تتستخدمش.
abstract class VaultKeyWrap {
  bool get available;

  Future<Uint8List> wrap(Uint8List keyBytes);

  /// بيرجع null لو المفتاح مش بيتفك على الجهاز ده (جهاز/حساب تاني، أو مسح بيانات التطبيق).
  Future<Uint8List?> unwrap(Uint8List wrapped);
}

class _DpapiWrap implements VaultKeyWrap {
  @override
  bool get available => Platform.isWindows && Dpapi.isAvailable;

  @override
  Future<Uint8List> wrap(Uint8List keyBytes) async => Dpapi.protect(keyBytes);

  @override
  Future<Uint8List?> unwrap(Uint8List wrapped) async => Dpapi.unprotect(wrapped);
}

class _AndroidKeystoreWrap implements VaultKeyWrap {
  static const MethodChannel _channel = MethodChannel('fahmt/vault_key');

  @override
  bool get available => Platform.isAndroid;

  @override
  Future<Uint8List> wrap(Uint8List keyBytes) async {
    final out = await _channel.invokeMethod<Uint8List>('wrap', <String, dynamic>{'data': keyBytes});
    if (out == null || out.isEmpty) {
      throw Exception('تعذر تأمين مفتاح التحميل على الجهاز.');
    }
    return out;
  }

  @override
  Future<Uint8List?> unwrap(Uint8List wrapped) async {
    try {
      return await _channel.invokeMethod<Uint8List>('unwrap', <String, dynamic>{'data': wrapped});
    } catch (_) {
      return null;
    }
  }
}

class _UnavailableWrap implements VaultKeyWrap {
  @override
  bool get available => false;

  @override
  Future<Uint8List> wrap(Uint8List keyBytes) async =>
      throw Exception('تشفير التحميلات مش متاح على النظام ده.');

  @override
  Future<Uint8List?> unwrap(Uint8List wrapped) async => null;
}

/// التغليف المناسب للنظام الحالي.
VaultKeyWrap get vaultKeyWrap {
  if (Platform.isWindows && Dpapi.isAvailable) return _DpapiWrap();
  if (Platform.isAndroid) return _AndroidKeystoreWrap();
  return _UnavailableWrap();
}
