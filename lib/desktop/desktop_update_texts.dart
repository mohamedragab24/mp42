import 'dart:io' show Platform;

/// نصوص التحديث على سطح المكتب (ملف ٣ — §7.6).
///
/// الملف بيحدد نصوص ويندوز بالحرف، وشاشة التحديث مشتركة مع أندرويد، فالنصوص
/// دي بتتستخدم على ويندوز بس، وأندرويد بيفضل على نصوصه الحالية.
class DesktopUpdateTexts {
  DesktopUpdateTexts._();

  static bool get isWindows => Platform.isWindows;

  /// «جار التحقق من وجود تحديث...»
  static const String checking = 'جار التحقق من وجود تحديث...';

  /// «تتوفر نسخة جديدة من فهمت (1.1.142). هل تريد التنزيل الآن؟»
  static String available(String version) =>
      'تتوفر نسخة جديدة من فهمت ($version). هل تريد التنزيل الآن؟';

  /// «جار تنزيل التحديث... [النسبة]»
  static String downloading(int gotBytes, int totalBytes) {
    final percent = totalBytes > 0 ? ((gotBytes / totalBytes) * 100).clamp(0, 100).round() : 0;
    return 'جار تنزيل التحديث... $percent%';
  }

  /// «التحديث جاهز. هل تريد إغلاق التطبيق وتثبيته الآن؟»
  static const String ready = 'التحديث جاهز. هل تريد إغلاق التطبيق وتثبيته الآن؟';

  /// «تعذر تنزيل التحديث. سنحاول مرة أخرى في المرة القادمة.»
  static const String failed = 'تعذر تنزيل التحديث. سنحاول مرة أخرى في المرة القادمة.';

  /// «لن تعمل النسخة الحالية بعد [التاريخ]. يجب التحديث الآن.»
  static String forcedUntil(String date) =>
      'لن تعمل النسخة الحالية بعد $date. يجب التحديث الآن.';

  /// السطر اللي تحت عنوان التحديث: نص الملف على ويندوز، والنص القديم لغيره.
  static String banner(String version) =>
      isWindows ? available(version) : 'يتوفر الآن تحديث جديد من التطبيق';

  /// سطر التحديث الإجباري.
  static String forcedLine(String? deadline) {
    if (!isWindows) return 'يجب تحديث التطبيق للمتابعة.';
    final d = (deadline ?? '').trim();
    return d.isEmpty ? 'يجب التحديث الآن.' : forcedUntil(d);
  }
}
