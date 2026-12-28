import 'package:flutter/material.dart';

/// شاشات الرفض على سطح المكتب (ملف ٣ §5).
///
/// كل حالة ليها نصها بالحرف من الملف، وزر «افتح على الموبايل» — مش زر إغلاق،
/// ومفيش أي محاولة تشغيل للفيديو على سطح المكتب.
enum DesktopBlockReason { course, group, request }

class DesktopBlockedScreen extends StatelessWidget {
  final DesktopBlockReason reason;

  /// سلوك «افتح على الموبايل»: بيوصّله للتطبيق/الرابط اللي بيفتح المحتوى على
  /// الموبايل. لو مش متظبط، الزر بيظهر زي ما هو والنص بيشرح البديل.
  final VoidCallback? onOpenOnMobile;

  const DesktopBlockedScreen({
    super.key,
    required this.reason,
    this.onOpenOnMobile,
  });

  static const String title = 'المشاهدة من سطح المكتب مش مفعّلة';
  static const String openOnMobile = 'افتح على الموبايل';

  /// نص كل حالة بالحرف (§5).
  static String detail(DesktopBlockReason reason) {
    switch (reason) {
      case DesktopBlockReason.course:
        return 'الكورس ده متاح من تطبيق الموبايل والتابلت بس. صاحبه لسه ما فعّلش سطح المكتب.';
      case DesktopBlockReason.group:
        return 'دروس المجموعة دي متاحة من تطبيق الموبايل والتابلت بس.';
      case DesktopBlockReason.request:
        return 'الجلسة دي متاحة من تطبيق الموبايل والتابلت بس، لأن العرض اللي اتقبل مكنش مفعّل فيه سطح المكتب.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(Icons.desktop_access_disabled, size: 56),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    detail(reason),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: onOpenOnMobile,
                    icon: const Icon(Icons.phone_android),
                    label: const Text(openOnMobile),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
