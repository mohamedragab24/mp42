import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// تشفير بيانات المستخدم على ويندوز بـDPAPI (CryptProtectData/CryptUnprotectData).
///
/// ليه: ملف الجلسة فيه refreshToken طويل الأجل. قبل كده كان بيتكتب نص صريح،
/// فأي عملية على نفس حساب ويندوز كانت تقدر تقراه وتاخد الحساب.
/// DPAPI بيشفّره بمفتاح مربوط بحساب المستخدم على الجهاز ده، فملف منسوخ لجهاز
/// تاني أو لحساب تاني مش بيتفك.
///
/// مفيش أي بناء أصلي جديد: بننادي crypt32.dll مباشرة بـdart:ffi.
final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;

  external Pointer<Uint8> pbData;
}

typedef _CryptProtectNative = Int32 Function(
    Pointer<_DataBlob> pDataIn,
    Pointer<Utf16> szDataDescr,
    Pointer<_DataBlob> pOptionalEntropy,
    Pointer<Void> pvReserved,
    Pointer<Void> pPromptStruct,
    Uint32 dwFlags,
    Pointer<_DataBlob> pDataOut);
typedef _CryptProtectDart = int Function(
    Pointer<_DataBlob> pDataIn,
    Pointer<Utf16> szDataDescr,
    Pointer<_DataBlob> pOptionalEntropy,
    Pointer<Void> pvReserved,
    Pointer<Void> pPromptStruct,
    int dwFlags,
    Pointer<_DataBlob> pDataOut);

typedef _CryptUnprotectNative = Int32 Function(
    Pointer<_DataBlob> pDataIn,
    Pointer<Utf16> szDataDescr,
    Pointer<_DataBlob> pOptionalEntropy,
    Pointer<Void> pvReserved,
    Pointer<Void> pPromptStruct,
    Uint32 dwFlags,
    Pointer<_DataBlob> pDataOut);
typedef _CryptUnprotectDart = int Function(
    Pointer<_DataBlob> pDataIn,
    Pointer<Utf16> szDataDescr,
    Pointer<_DataBlob> pOptionalEntropy,
    Pointer<Void> pvReserved,
    Pointer<Void> pPromptStruct,
    int dwFlags,
    Pointer<_DataBlob> pDataOut);

typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void>);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void>);

/// CRYPTPROTECT_UI_FORBIDDEN — مفيش أي واجهة تظهر للمستخدم.
const int _uiForbidden = 0x1;

class Dpapi {
  static DynamicLibrary? _crypt32;
  static DynamicLibrary? _kernel32;
  static _CryptProtectDart? _protect;
  static _CryptUnprotectDart? _unprotect;
  static _LocalFreeDart? _localFree;

  /// متاح على ويندوز بس (DPAPI مالوش وجود على أندرويد/iOS).
  static bool get isAvailable => Platform.isWindows;

  static void _ensure() {
    if (_protect != null) return;
    _crypt32 ??= DynamicLibrary.open('crypt32.dll');
    _kernel32 ??= DynamicLibrary.open('kernel32.dll');
    _protect = _crypt32!
        .lookupFunction<_CryptProtectNative, _CryptProtectDart>('CryptProtectData');
    _unprotect = _crypt32!.lookupFunction<_CryptUnprotectNative,
        _CryptUnprotectDart>('CryptUnprotectData');
    _localFree =
        _kernel32!.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');
  }

  /// بيشفّر [plain] ويرجّع البايتات المشفّرة. بيرمي لو فشل.
  static Uint8List protect(Uint8List plain) {
    _ensure();
    final inBlob = calloc<_DataBlob>();
    final outBlob = calloc<_DataBlob>();
    final inBuf = calloc<Uint8>(plain.isEmpty ? 1 : plain.length);
    try {
      inBuf.asTypedList(plain.length).setAll(0, plain);
      inBlob.ref.cbData = plain.length;
      inBlob.ref.pbData = inBuf;
      final ok = _protect!(inBlob, nullptr, nullptr, nullptr, nullptr,
          _uiForbidden, outBlob);
      if (ok == 0) {
        throw StateError('CryptProtectData failed (${_lastError()})');
      }
      final len = outBlob.ref.cbData;
      final out = Uint8List.fromList(outBlob.ref.pbData.asTypedList(len));
      return out;
    } finally {
      if (outBlob.ref.pbData != nullptr) {
        _localFree!(outBlob.ref.pbData.cast());
      }
      calloc.free(inBlob);
      calloc.free(outBlob);
      calloc.free(inBuf);
    }
  }

  /// بيفك تشفير [cipher] — بيرجّع null لو الملف مش بتاع نفس المستخدم/الجهاز.
  static Uint8List? unprotect(Uint8List cipher) {
    _ensure();
    final inBlob = calloc<_DataBlob>();
    final outBlob = calloc<_DataBlob>();
    final inBuf = calloc<Uint8>(cipher.isEmpty ? 1 : cipher.length);
    try {
      inBuf.asTypedList(cipher.length).setAll(0, cipher);
      inBlob.ref.cbData = cipher.length;
      inBlob.ref.pbData = inBuf;
      final ok = _unprotect!(inBlob, nullptr, nullptr, nullptr, nullptr,
          _uiForbidden, outBlob);
      if (ok == 0) return null;
      final len = outBlob.ref.cbData;
      return Uint8List.fromList(outBlob.ref.pbData.asTypedList(len));
    } catch (_) {
      return null;
    } finally {
      if (outBlob.ref.pbData != nullptr) {
        _localFree!(outBlob.ref.pbData.cast());
      }
      calloc.free(inBlob);
      calloc.free(outBlob);
      calloc.free(inBuf);
    }
  }

  static int _lastError() {
    try {
      return _kernel32!
          .lookupFunction<Uint32 Function(), int Function()>('GetLastError')();
    } catch (_) {
      return -1;
    }
  }
}
