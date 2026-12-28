// سطح إجباري للاختبار فقط: بيرسم التطبيق بالمقاس المطلوب (1920×1080 مثلاً)
// وبعدين يصغّره عشان يدخل في نافذة ماكينة الاختبار (1024×768). التصوير بعد كده
// بيتم بـpixelRatio عالي، فالنتيجة صورة بنفس مقاس الشاشة المطلوبة وبجودة كاملة.
// القيمة null في الاستخدام العادي (مفيش أي تأثير على التطبيق).
import 'dart:math' as math;

import 'package:flutter/material.dart';

final ValueNotifier<Size?> forcedSurface = ValueNotifier<Size?>(null);

/// مفتاح على السطح نفسه — الاختبار بيستخدمه عشان يصوّر المنطقة بالظبط
/// (المقاس بعد التصغير) بدل تخمين الإحداثيات.
final GlobalKey forcedSurfaceKey = GlobalKey();

class ForcedSurface extends StatelessWidget {
  const ForcedSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Size?>(
      valueListenable: forcedSurface,
      builder: (context, size, _) {
        if (size == null) return child;
        return LayoutBuilder(
          builder: (context, box) {
            final availW = box.maxWidth.isFinite ? box.maxWidth : size.width;
            final availH = box.maxHeight.isFinite ? box.maxHeight : size.height;
            final scale = math.min(availW / size.width, availH / size.height);
            return Transform.scale(
              scale: scale,
              // topLeft (مش topStart): التطبيق RTL فـtopStart بيحط المحتوى على اليمين
              // ويسيب فراغ على الشمال في الصورة.
              alignment: Alignment.topLeft,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(size: size, devicePixelRatio: 1),
                child: SizedBox(key: forcedSurfaceKey, width: size.width, height: size.height, child: child),
              ),
            );
          },
        );
      },
    );
  }
}
