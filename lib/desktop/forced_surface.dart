// سطح إجباري للاختبار فقط: بيخلي التطبيق يترسم بمقاس معيّن (1920×1080 مثلاً)
// حتى لو نافذة ويندوز أصغر من كده، عشان صور المقاسات في جولة الاختبار تبقى
// بمقاسها الحقيقي مش مصغّرة. القيمة null في الاستخدام العادي (مفيش أي تأثير).
import 'package:flutter/material.dart';

final ValueNotifier<Size?> forcedSurface = ValueNotifier<Size?>(null);

class ForcedSurface extends StatelessWidget {
  const ForcedSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Size?>(
      valueListenable: forcedSurface,
      builder: (context, size, _) {
        if (size == null) return child;
        // بدون ClipRect: الـClipRect بيقصّ على مقاس النافذة الحقيقي،
        // فالمحتوى كان بيتقصّ عند عرض النافذة بدل المقاس المطلوب.
        return OverflowBox(
            alignment: AlignmentDirectional.topStart,
            minWidth: size.width,
            maxWidth: size.width,
            minHeight: size.height,
            maxHeight: size.height,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(size: size, devicePixelRatio: 1),
              child: SizedBox(width: size.width, height: size.height, child: child),
            ),
        );
      },
    );
  }
}
