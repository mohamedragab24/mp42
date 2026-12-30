import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// SHR-32: قواعد نص الأزرار.
/// - نص الزر 2–3 كلمات (وأقصى 24 حرف).
/// - التفاصيل (السعر/الوسيلة/الشرط) في سطر أصغر **تحت** الزر، مش جواه.
/// - الزر بيمتد بعرض سطر العنوان، وأقصى عرض 220.
/// - سطر التفاصيل: 11sp على أندرويد (12px ويندوز، 13sp ويب).
class ActionButton extends StatelessWidget {
  final String label;
  final String? detail;
  final VoidCallback? onPressed;
  final bool filled;
  final IconData? icon;
  const ActionButton({
    super.key,
    required this.label,
    this.detail,
    this.onPressed,
    this.filled = true,
    this.icon,
  });

  static const double maxWidth = 220;
  static const double detailSize = 11;

  @override
  Widget build(BuildContext context) {
    Widget inner() => Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 6)],
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            height: 44,
            child: filled
                ? FilledButton(onPressed: onPressed, child: inner())
                : OutlinedButton(onPressed: onPressed, child: inner()),
          ),
          if (detail != null && detail!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(detail!, textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: detailSize, color: AppColors.muted, height: 1.4)),
            ),
        ],
      ),
    );
  }
}
