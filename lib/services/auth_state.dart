import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import 'rest_auth_service.dart';

/// حالة تسجيل الدخول على المنصة الحالية.
///
/// ليه: على ويندوز حزمة firebase_auth مالهاش تنفيذ، فـ`FirebaseAuth.currentUser`
/// بيفضل null دايمًا — والراوتر كان بيعتمد عليه، فبعد أي تسجيل دخول ناجح كان
/// بيرجّع المستخدم لشاشة الدخول (ومنه كانت حلقة /offline ⇄ /login).
/// المصدر على ويندوز هو جلسة REST المحفوظة.
class AuthState {
  AuthState._();

  /// على ويندوز بس — بيتقرا من الراوتر وشاشة الدخول.
  static final ValueNotifier<bool> windowsSignedIn = ValueNotifier<bool>(false);

  static bool get usesRestAuth => Platform.isWindows;

  /// بتتنادى مرة عند بدء التطبيق على ويندوز: بتقرا الجلسة المحفوظة (لو موجودة).
  static Future<void> initWindows() async {
    if (!Platform.isWindows) return;
    try {
      final session = await RestAuthService().restore();
      windowsSignedIn.value = session != null;
    } catch (_) {
      windowsSignedIn.value = false;
    }
  }

  static void markSignedIn() => windowsSignedIn.value = true;
  static void markSignedOut() => windowsSignedIn.value = false;
}
