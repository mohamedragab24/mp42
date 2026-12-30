import 'package:flutter/material.dart';

import '../services/desktop_api_service.dart';
import '../theme/app_theme.dart';

/// ج-٣ / ج-٤: تقييد تقديم العروض.
///
/// السيرفر بيحط `users/{uid}.istifhamCancelRestriction = {active, sinceMs,
/// untilMs, count, windowDays, type}` بعد ٥ إلغاءات في ٣٠ يوم، والتقييد
/// بينتهي لوحده بمقارنة `untilMs` بالوقت الحالي (مفيش مهمة مجدولة).
class IstifhamRestriction {
  final bool active;
  final int untilMs;
  final int count;
  final int windowDays;

  const IstifhamRestriction({
    required this.active,
    this.untilMs = 0,
    this.count = 0,
    this.windowDays = 0,
  });

  static const IstifhamRestriction none = IstifhamRestriction(active: false);

  /// الشرط المعتمد: `active && untilMs > now`.
  bool get isActive {
    if (!active || untilMs <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch < untilMs;
  }

  static int _asInt(dynamic v) {
    if (v is num) return v.toInt();
    return int.tryParse('${v ?? ''}') ?? 0;
  }

  static IstifhamRestriction from(dynamic raw) {
    if (raw is! Map) return none;
    return IstifhamRestriction(
      active: raw['active'] == true,
      untilMs: _asInt(raw['untilMs']),
      count: _asInt(raw['count']),
      windowDays: _asInt(raw['windowDays']),
    );
  }

  String get dateLabel {
    if (untilMs <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(untilMs);
    return '${d.year}/${d.month}/${d.day}';
  }

  String get message {
    final date = dateLabel;
    final head = date.isEmpty ? 'تقديم العروض مقفول مؤقتًا.' : 'تقديم العروض مقفول لحد $date.';
    if (count <= 0) return head;
    return '$head بسبب $count إلغاء${windowDays > 0 ? ' في $windowDays يوم' : ''}.';
  }

  /// التقييد بييجي من السيرفر مع بيانات الحساب (سطح المكتب مالوش Firestore).
  static Future<IstifhamRestriction> load() async {
    try {
      final api = DesktopApiService();
      final b = await api.bootstrap(await api.token());
      final user = b['user'];
      final raw = b['istifhamCancelRestriction'] ??
          b['istifham_cancel_restriction'] ??
          (user is Map ? user['istifhamCancelRestriction'] : null);
      return from(raw);
    } catch (_) {
      return none;
    }
  }
}

/// أسباب الإلغاء المعتمدة على السيرفر — نفس القايمة، والوصف عربي.
class IstifhamCancelReason {
  final String code;
  final String label;
  const IstifhamCancelReason(this.code, this.label);

  static const String other = 'other';

  static const List<IstifhamCancelReason> all = <IstifhamCancelReason>[
    IstifhamCancelReason('schedule_conflict', 'تعارض في المواعيد'),
    IstifhamCancelReason('student_no_show', 'الطالب ما حضرش'),
    IstifhamCancelReason('out_of_scope', 'خارج نطاق تخصصي'),
    IstifhamCancelReason('emergency', 'ظرف طارئ'),
    IstifhamCancelReason('other', 'سبب تاني'),
  ];

  static String labelOf(String code) {
    for (final r in all) {
      if (r.code == code) return r.label;
    }
    return code;
  }
}

/// حوار سبب الإلغاء: سبب إجباري، وملاحظة ١٠ حروف على الأقل لو السبب «تاني».
/// يرجّع null لو المستخدم رجع.
Future<({String code, String note})?> askIstifhamCancelReason(BuildContext context) async {
  String code = IstifhamCancelReason.all.first.code;
  final note = TextEditingController();
  final res = await showDialog<({String code, String note})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const Text('إلغاء الاستفهام'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('اختار سبب الإلغاء. كل إلغاء بيتحسب في العدّاد.',
                style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.6)),
            const SizedBox(height: 10),
            for (final r in IstifhamCancelReason.all)
              RadioListTile<String>(
                key: ValueKey('cancel-reason-${r.code}'),
                dense: true,
                value: r.code,
                groupValue: code,
                onChanged: (v) => setLocal(() => code = v ?? code),
                title: Text(r.label, style: const TextStyle(fontSize: 13.5)),
              ),
            if (code == IstifhamCancelReason.other)
              TextField(
                key: const ValueKey('cancel-reason-note'),
                controller: note,
                maxLength: 400,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'اكتب السبب (١٠ حروف على الأقل)'),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
          FilledButton(
            key: const ValueKey('cancel-confirm'),
            onPressed: () {
              final n = note.text.trim();
              if (code == IstifhamCancelReason.other && n.length < 10) return;
              Navigator.pop(ctx, (code: code, note: n));
            },
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    ),
  );
  note.dispose();
  return res;
}

/// بانر التقييد — بيظهر في «عروضي» و«تصفح الطلبات» وشاشة تقديم العرض.
class IstifhamRestrictionBanner extends StatelessWidget {
  const IstifhamRestrictionBanner({super.key, required this.restriction, this.extra = ''});

  final IstifhamRestriction restriction;
  final String extra;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('istifham-restriction-banner'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD97706).withOpacity(0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.block, size: 18, color: Color(0xFFB45309)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(restriction.message,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF7C2D12))),
                if (extra.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(extra.trim(),
                        style: const TextStyle(fontSize: 12, color: Color(0xFF92400E), height: 1.6)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
