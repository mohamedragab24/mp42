import 'package:flutter/material.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

/// W-47: أحداث ما بعد الجلسة على ويندوز (كانت على أندرويد بس):
/// تقييم الجلسة (جودة + تقييم المُفهّم + تعليق + إخفاء الاسم) وشكوى على الجلسة.
class SessionFeedback {
  SessionFeedback._();

  static String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  /// بطاقة التقييم بعد إنهاء/مغادرة الجلسة.
  static Future<void> showRating(BuildContext context, String sessionId) async {
    if (sessionId.isEmpty) return;
    var quality = 5;
    var mufhemRating = 5;
    var anonymous = false;
    final comment = TextEditingController();
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('قيّم الجلسة'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Expanded(child: Text('جودة الجلسة')),
                _Stars(value: quality, onChanged: (v) => setS(() => quality = v)),
              ]),
              Row(children: [
                const Expanded(child: Text('تقييم المُفهّم')),
                _Stars(value: mufhemRating, onChanged: (v) => setS(() => mufhemRating = v)),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: comment,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'تعليق (اختياري)'),
              ),
              Row(children: [
                Checkbox(value: anonymous, onChanged: (v) => setS(() => anonymous = v ?? false)),
                const Expanded(child: Text('أخِف اسمي')),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بعدين')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إرسال')),
          ],
        ),
      ),
    );
    final text = comment.text.trim();
    comment.dispose();
    if (sent != true) return;
    try {
      await DesktopActionsService.instance.call('submitRating', {
        'sessionId': sessionId,
        'quality': quality,
        'mufhemRating': mufhemRating,
        'comment': text,
        'anonymous': anonymous,
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('شكرًا، اتسجل تقييمك.')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر إرسال التقييم: ${_msg(e)}')));
    }
  }

  /// شكوى على الجلسة (بتوصل للأدمن).
  static Future<void> fileComplaint(BuildContext context, String sessionId) async {
    if (sessionId.isEmpty) return;
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('شكوى على الجلسة'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'اكتب المشكلة'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('إرسال')),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || reason.isEmpty) return;
    try {
      await DesktopActionsService.instance.call('fileSessionComplaint', {
        'sessionId': sessionId,
        'reason': reason,
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('وصلت شكوتك للإدارة.')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر إرسال الشكوى: ${_msg(e)}')));
    }
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 1; i <= 5; i++)
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => onChanged(i),
          icon: Icon(i <= value ? Icons.star : Icons.star_border, color: AppColors.gold, size: 20),
        ),
    ]);
  }
}
