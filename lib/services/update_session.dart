/// منع حلقة تحديث في نفس الجلسة.
///
/// بعد ما المستخدم يجرّب تثبيت النسخة الجديدة ولسه التطبيق القديم شغال
/// (رجّع من نافذة أندرويد مثلًا)، مش بنعيد عرض شاشة التحديث ولا ننزّل الملف
/// تاني لنفس النسخة. الحالة في الذاكرة بس، فإعادة فتح التطبيق بتبدأ من جديد.
class UpdateSession {
  UpdateSession._();

  static final Set<int> _handled = <int>{};

  static bool isHandled(int versionCode) => versionCode > 0 && _handled.contains(versionCode);

  static void markHandled(int versionCode) {
    if (versionCode > 0) _handled.add(versionCode);
  }

  /// للاختبارات فقط.
  static void reset() => _handled.clear();
}
