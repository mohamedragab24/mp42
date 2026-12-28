import 'dart:io' show Platform;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'desktop_api_service.dart';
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

  /// نت مقطوع/ضعيف وقت التحقق من الجلسة (W-06): الجلسة موجودة والتوكن مش ملغي،
  /// فبنسمح بالشاشات اللي بتشتغل من كاش بدل ما نطرد المستخدم لشاشة الدخول.
  static final ValueNotifier<bool> windowsOffline = ValueNotifier<bool>(false);

  static bool get usesRestAuth => Platform.isWindows;

  /// بتتنادى مرة عند بدء التطبيق على ويندوز: بتقرا الجلسة المحفوظة (لو موجودة).
  static Future<void> initWindows() async {
    if (!Platform.isWindows) return;
    try {
      final session = await RestAuthService().restore();
      windowsOffline.value = false;
      windowsSignedIn.value = session != null;
      if (session != null) {
        setProfile(name: session.displayName, mail: session.email, id: session.uid);
        // الرقم التعريفي والموبايل مش في ملف الجلسة، فبنجيبهم من السيرفر في الخلفية
        // عشان العلامة المائية تبقى كاملة من أول فتح.
        unawaited(_loadProfileFromServer());
      }
    } on RestAuthException catch (e) {
      // W-06: انتهاء التوكن مع نت ضعيف مش سبب لطرد المستخدم.
      if (e.code == 'network' || e.code == 'timeout') {
        final stored = await RestAuthService().hasStoredSession();
        windowsSignedIn.value = stored;
        windowsOffline.value = stored;
        return;
      }
      // التوكن ملغي/الحساب مقفول فعلاً: نمسح الجلسة ونروح للدخول.
      await RestAuthService().signOut();
      windowsSignedIn.value = false;
      windowsOffline.value = false;
    } catch (_) {
      windowsSignedIn.value = false;
    }
  }

  /// إعادة المحاولة من شاشة الدخول لما النت يرجع (W-06).
  static Future<void> retryWindowsSession() => initWindows();

  /// معرّف المستخدم من جلسة REST — الشاشات اللي كانت بتاخده من FirebaseAuth
  /// (زي التحميلات) بتستخدمه على ويندوز.
  static final ValueNotifier<String> uid = ValueNotifier<String>('');

  /// اسم المستخدم وإيميله — للعرض في القائمة الجانبية بدل ما يفضلوا فاضيين.
  static final ValueNotifier<String> displayName = ValueNotifier<String>('');
  static final ValueNotifier<String> email = ValueNotifier<String>('');
  static final ValueNotifier<String> phone = ValueNotifier<String>('');
  static final ValueNotifier<String> publicId = ValueNotifier<String>('');

  /// وضع الحساب الحالي: mufhem | mustafhem (بيتبدّل من شاشة حسابي).
  static final ValueNotifier<String> role = ValueNotifier<String>('');

  static void setProfile({String? name, String? mail, String? id, String? tel, String? pub}) {
    if (id != null && id.trim().isNotEmpty) uid.value = id.trim();
    if (tel != null && tel.trim().isNotEmpty) phone.value = tel.trim();
    if (pub != null && pub.trim().isNotEmpty) publicId.value = pub.trim();
    if (name != null && name.trim().isNotEmpty) displayName.value = name.trim();
    if (mail != null && mail.trim().isNotEmpty) email.value = mail.trim();
  }

  static Future<void> _loadProfileFromServer() async {
    try {
      final data = await DesktopApiService().bootstrap(await DesktopApiService().token());
      final p = (data['profile'] as Map?) ?? const {};
      setProfile(
        name: (p['fullName'] ?? '').toString(),
        mail: (p['email'] ?? '').toString(),
        id: (p['uid'] ?? '').toString(),
        tel: (p['phone'] ?? '').toString(),
        pub: (p['publicId'] ?? '').toString(),
      );
    } catch (_) {
      // فشل شبكة: العلامة المائية هتشتغل بالاسم والإيميل لحد ما يحصل دخول تاني.
    }
  }

  static void markSignedIn() => windowsSignedIn.value = true;

  static void markSignedOut() {
    windowsSignedIn.value = false;
    windowsOffline.value = false;
    uid.value = '';
    phone.value = '';
    publicId.value = '';
    displayName.value = '';
    email.value = '';
  }
}
