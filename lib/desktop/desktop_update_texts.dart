import 'dart:io' show Platform;

/// نصوص التحديث (ملف ٣ — §7.6).
///
/// نصوص الملف بقت هي النصوص الوحيدة على أندرويد وويندوز (قرار محمد)، والشاشة
/// المشتركة بتستخدمها من هنا عشان يبقى فيه مصدر واحد للنص.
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

  /// نص واحد للمنصتين (قرار محمد: نفس النصوص على أندرويد وويندوز).
  static String banner(String version) => available(version);

  /// سطر التحديث الإجباري — بنفس النص على المنصتين.
  static String forcedLine(String? deadline) {
    final d = (deadline ?? '').trim();
    return d.isEmpty ? 'يجب التحديث الآن.' : forcedUntil(d);
  }
}
