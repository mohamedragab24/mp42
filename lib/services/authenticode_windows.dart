import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// GUID بتاع WinVerifyTrust (dart:ffi مالوش نوع GUID جاهز).
final class GUID extends Struct {
  @Uint32()
  external int Data1;
  @Uint16()
  external int Data2;
  @Uint16()
  external int Data3;
  @Array(8)
  external Array<Uint8> Data4;
}

/// حالة توقيع ملف على ويندوز (W-11).
enum AuthenticodeStatus {
  /// الملف مش موقّع خالص.
  unsigned,

  /// توقيع صالح ومُعتمد.
  valid,

  /// فيه توقيع لكنه غلط/منتهي/غير موثوق.
  invalid,

  /// مش قدرنا نفحص (منصة غير ويندوز أو خطأ داخلي).
  unknown,
}

/// فحص توقيع Authenticode لمثبّت ويندوز عبر WinVerifyTrust مباشرة (بدون أي حزمة).
///
/// القاعدة اللي بنمشي عليها (قرار ماين): الملف اللي توقيعه غلط بيتمسح وبيترفض
/// تشغيله؛ الملف غير الموقّع بيتساب لحد ما شهادة التوقيع تتحط في الـCI.
class AuthenticodeVerifier {
  AuthenticodeVerifier._();

  static const int _trustENoSig = 0x800B0100; // TRUST_E_NOSIGNATURE

  static AuthenticodeStatus verify(String path) {
    if (!Platform.isWindows) return AuthenticodeStatus.unknown;
    try {
      final wintrust = DynamicLibrary.open('wintrust.dll');
      final fn = wintrust.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<GUID>, Pointer<Void>),
          int Function(Pointer<Void>, Pointer<GUID>, Pointer<Void>)>('WinVerifyTrust');

      final filePath = path.toNativeUtf16();
      // WINTRUST_FILE_INFO (x64): cbStruct, pcwszFilePath, hFile, pgKnownSubject
      final fileInfo = calloc<Uint8>(32);
      final f = fileInfo.cast<Uint32>();
      f.value = 32;
      (fileInfo + 8).cast<Pointer<Utf16>>().value = filePath;
      (fileInfo + 16).cast<Pointer<Void>>().value = nullptr;
      (fileInfo + 24).cast<Pointer<Void>>().value = nullptr;

      // WINTRUST_DATA (x64، بدون pSignatureSettings)
      final data = calloc<Uint8>(80);
      void putU32(int off, int v) => (data + off).cast<Uint32>().value = v;
      void putPtr(int off, Pointer<Void> p) => (data + off).cast<Pointer<Void>>().value = p;
      putU32(0, 80); // cbStruct
      putPtr(8, nullptr); // pPolicyCallbackData
      putPtr(16, nullptr); // pSIPClientData
      putU32(24, 2); // dwUIChoice = WTD_UI_NONE
      putU32(28, 0); // fdwRevocationChecks = WTD_REVOKE_NONE
      putU32(32, 1); // dwUnionChoice = WTD_CHOICE_FILE
      putPtr(40, fileInfo.cast<Void>()); // pFile
      putU32(48, 1); // dwStateAction = WTD_STATEACTION_VERIFY
      putPtr(56, nullptr); // hWVTStateData
      putPtr(64, nullptr); // pwszURLReference
      putU32(72, 0); // dwProvFlags
      putU32(76, 0); // dwUIContext

      final action = calloc<GUID>();
      // {00AAC56B-CD44-11d0-8CC2-00C04FC295EE}
      action.ref.Data1 = 0x00AAC56B;
      action.ref.Data2 = 0xCD44;
      action.ref.Data3 = 0x11D0;
      final tail = <int>[0x8C, 0xC2, 0x00, 0xC0, 0x4F, 0xC2, 0x95, 0xEE];
      for (var i = 0; i < 8; i++) {
        action.ref.Data4[i] = tail[i];
      }

      final rc = fn(nullptr, action, data.cast<Void>());

      // إغلاق حالة التحقق (تحرير الموارد).
      putU32(48, 2); // WTD_STATEACTION_CLOSE
      fn(nullptr, action, data.cast<Void>());

      calloc.free(action);
      calloc.free(data);
      calloc.free(fileInfo);
      calloc.free(filePath);

      if (rc == 0) return AuthenticodeStatus.valid;
      if (rc == _trustENoSig) return AuthenticodeStatus.unsigned;
      // أي كود تاني (توقيع مكسور، شهادة منتهية، ناشر غير موثوق) = غير صالح.
      return AuthenticodeStatus.invalid;
    } catch (_) {
      return AuthenticodeStatus.unknown;
    }
  }

  /// رسالة عربية للعرض عند رفض الملف.
  static String describe(AuthenticodeStatus s) {
    switch (s) {
      case AuthenticodeStatus.invalid:
        return 'توقيع الملف غلط أو منتهي، فمش هنثبّته.';
      case AuthenticodeStatus.unsigned:
        return 'الملف مش موقّع رقميًا.';
      default:
        return '';
    }
  }

  /// هل الملف موقّع بتوقيع مكسور (يستحق الرفض)؟
  static bool isBroken(AuthenticodeStatus s) => s == AuthenticodeStatus.invalid;
}
