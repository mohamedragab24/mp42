import 'dart:io' show Platform;

import 'package:win32/win32.dart';

/// فهمت — تطبيق سطح المكتب (ملف ٣ §4.1)
/// استثناء نافذة المشغل من تسجيل الشاشة. Windows 10 2004 (build 19041) وما بعده.
const int wdaExcludeFromCapture = 0x00000011;

/// نفّذها بعد إنشاء النافذة، وعلى نافذة المشغل بس (عشان المستخدم يفضل يقدر
/// يعمل سكرين شوت لصفحة الأسئلة)، وكرّرها مع كل نافذة مشغل جديدة.
bool excludeFromCapture() {
  if (!Platform.isWindows) return false;
  final hwnd = GetActiveWindow();
  return SetWindowDisplayAffinity(hwnd, wdaExcludeFromCapture) != 0;
}
