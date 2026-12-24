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
      if (session != null) setProfile(name: session.displayName, mail: session.email, id: session.uid);
    } catch (_) {
      windowsSignedIn.value = false;
    }
  }

  /// معرّف المستخدم من جلسة REST — الشاشات اللي كانت بتاخده من FirebaseAuth
  /// (زي التحميلات) بتستخدمه على ويندوز.
  static final ValueNotifier<String> uid = ValueNotifier<String>('');

  /// اسم المستخدم وإيميله — للعرض في القائمة الجانبية بدل ما يفضلوا فاضيين.
  static final ValueNotifier<String> displayName = ValueNotifier<String>('');
  static final ValueNotifier<String> email = ValueNotifier<String>('');

  static void setProfile({String? name, String? mail, String? id}) {
    if (id != null && id.trim().isNotEmpty) uid.value = id.trim();
    if (name != null && name.trim().isNotEmpty) displayName.value = name.trim();
    if (mail != null && mail.trim().isNotEmpty) email.value = mail.trim();
  }

  static void markSignedIn() => windowsSignedIn.value = true;

  static void markSignedOut() {
    windowsSignedIn.value = false;
    uid.value = '';
    displayName.value = '';
    email.value = '';
  }
}
